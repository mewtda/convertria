require 'will_paginate/array'


module CartRecovery
  # Relatório da recuperação de carrinho num período: números, séries dos gráficos e a lista de checkouts
  # com a conversão de cada um.
  #
  # Conversão: o sync só traz checkouts em aberto da Shopify, então completed_at quase nunca chega. A compra
  # é achada nos pedidos da loja: o primeiro pedido não cancelado, feito até CONVERSION_WINDOW depois do
  # checkout, pelo mesmo cliente (vínculo da Shopify, e-mail ou os 8 últimos dígitos do telefone, que casam
  # com ou sem o 9 extra e o +55). Comprou depois da mensagem = recuperado pela automação; antes dela ou sem
  # mensagem = compra espontânea.
  class Report
    CONVERSION_WINDOW = 7.days
    PERIODS = [7, 30, 90].freeze
    STATUSES = {
      'converted' => 'Convertidos pela mensagem',
      'organic' => 'Compraram sem a mensagem',
      'queued' => 'Na fila',
      'sent' => 'Enviada',
      'delivered' => 'Entregue',
      'read' => 'Lida',
      'failed' => 'Falhou',
      'expired' => 'Expirados (sem envio)',
      'no_phone' => 'Sem telefone'
    }.freeze
    TIME_BUCKETS = [
      ['Até 1h', 1.hour], ['1–6h', 6.hours], ['6–24h', 24.hours], ['1–3 dias', 3.days], ['3–7 dias', 7.days]
    ].freeze

    Row = Struct.new(:checkout, :order, :stage, keyword_init: true) do
      def converted? = stage == 'converted'
      def organic? = stage == 'organic'
      def bought? = order.present? || checkout.completed_at.present?
      def coupon_used?
        code = checkout.first_coupon_code.presence
        code.present? && order&.discount_code.to_s.split(/[,\s]+/).any? { |c| c.casecmp?(code) }
      end

      def bought_at = order&.shopify_creation_date || checkout.completed_at
      def revenue = (order&.total_price || checkout.total_price).to_d
      def time_to_buy = bought_at && checkout.checkout_created_at && (bought_at - checkout.checkout_created_at)
      def time_after_message = bought_at && checkout.first_notified_at && (bought_at - checkout.first_notified_at)

      def name
        checkout.customer&.name.presence || checkout.customer_name.presence || checkout.email.presence || 'Cliente sem nome'
      end
    end

    attr_reader :from, :to

    def initialize(client, from:, to:, since: nil)
      @client = client
      @from = [from, since&.beginning_of_day].compact.max
      @to = to
    end

    def rows
      @rows ||= build_rows
    end

    def filter(status: nil, q: nil, coupon: nil, clicked: nil, sort: nil)
      list = rows
      list = list.select { |row| row.stage == status } if STATUSES.key?(status)
      list = list.select(&:coupon_used?) if coupon == 'used'
      list = list.select { |row| row.checkout.link_clicks.to_i.positive? } if clicked == '1'
      if q.present?
        term = q.to_s.downcase.strip
        digits = term.gsub(/\D/, '')
        list = list.select do |row|
          c = row.checkout
          [row.name, c.email].compact.any? { |v| v.downcase.include?(term) } ||
            (digits.length >= 4 && c.phone.to_s.gsub(/\D/, '').include?(digits))
        end
      end
      sort_rows(list, sort)
    end

    def summary
      @summary ||= begin
        with_phone = rows.select { |r| r.checkout.phone.present? }
        sent = rows.select { |r| r.checkout.first_notified_at.present? && r.checkout.skip_reason.blank? }
        delivered = sent.count { |r| %w[delivered read].include?(r.checkout.whatsapp_status) }
        read = sent.count { |r| r.checkout.whatsapp_status == 'read' }
        clicked = sent.count { |r| r.checkout.link_clicks.to_i.positive? }
        failed = rows.count { |r| r.checkout.skip_reason.present? || r.checkout.whatsapp_status == 'failed' }
        converted = rows.select(&:converted?)
        organic = rows.select(&:organic?)
        recovered = converted.sum(&:revenue)
        with_coupon, without_coupon = converted.partition(&:coupon_used?)
        coupon_total = with_coupon.sum(&:revenue)
        no_coupon_total = without_coupon.sum(&:revenue)
        total = rows.sum { |r| r.checkout.total_price.to_d }

        {
          count: rows.size, with_phone: with_phone.size, total:,
          average_ticket: rows.empty? ? 0.to_d : (total / rows.size).round(2),
          sent: sent.size, delivered:, read:, failed:, clicked:,
          click_rate: percent(clicked, sent.size),
          converted: converted.size, recovered_total: recovered,
          recovered_ticket: converted.empty? ? 0.to_d : (recovered / converted.size).round(2),
          organic: organic.size, organic_total: organic.sum(&:revenue),
          # Recuperado separado: com o cupom da automação no pedido × sem ele (só a mensagem).
          coupon_used: with_coupon.size, coupon_total:, coupon_recovery_rate: percent(coupon_total, total),
          no_coupon: without_coupon.size, no_coupon_total:, no_coupon_recovery_rate: percent(no_coupon_total, total),
          conversion_rate: percent(converted.size, sent.size),
          delivery_rate: percent(delivered, sent.size),
          read_rate: percent(read, delivered),
          recovery_rate: percent(recovered, total),
          median_hours_to_buy: median(converted.filter_map(&:time_after_message)).then { |s| s && (s / 3600.0).round(1) }
        }
      end
    end

    # Valores por dia (do checkout) para o gráfico diário.
    def daily
      days = (from.to_date..to.to_date).to_a
      by_day = rows.group_by { |r| r.checkout.checkout_created_at.in_time_zone.to_date }
      {
        labels: days.map { |d| d.strftime('%d/%m') },
        abandoned: days.map { |d| by_day.fetch(d, []).size },
        sent: days.map { |d| by_day.fetch(d, []).count { |r| r.checkout.first_notified_at.present? } },
        converted: days.map { |d| by_day.fetch(d, []).count(&:converted?) },
        revenue: days.map { |d| by_day.fetch(d, []).select(&:converted?).sum(&:revenue).to_f.round(2) },
        abandoned_value: days.map { |d| by_day.fetch(d, []).sum { |r| r.checkout.total_price.to_f }.round(2) }
      }
    end

    def funnel
      s = summary
      [['Abandonados', s[:count]], ['Com telefone', s[:with_phone]], ['Mensagem enviada', s[:sent]],
       ['Entregue', s[:delivered]], ['Lida', s[:read]], ['Clicou no link', s[:clicked]], ['Compraram', s[:converted]]]
    end

    def by_hour
      counts = rows.group_by { |r| r.checkout.checkout_created_at.in_time_zone.hour }.transform_values(&:size)
      (0..23).map { |h| counts.fetch(h, 0) }
    end

    def by_weekday
      counts = rows.group_by { |r| r.checkout.checkout_created_at.in_time_zone.wday }.transform_values(&:size)
      [1, 2, 3, 4, 5, 6, 0].map { |d| counts.fetch(d, 0) }
    end

    def stages
      counts = rows.group_by(&:stage).transform_values(&:size)
      STATUSES.filter_map { |key, label| [label, counts[key]] if counts[key].to_i.positive? }
    end

    def time_to_convert
      times = rows.select(&:converted?).filter_map(&:time_after_message)
      TIME_BUCKETS.each_with_index.map do |(label, limit), i|
        floor = i.zero? ? -Float::INFINITY : TIME_BUCKETS[i - 1][1]
        [label, times.count { |t| t > floor && t <= limit }]
      end
    end

    # Produtos que mais aparecem nos carrinhos abandonados (e quantos desses foram recuperados).
    def top_products(limit = 8)
      stats = Hash.new { |h, k| h[k] = { carts: 0, units: 0, recovered: 0 } }
      rows.each do |row|
        Array(row.checkout.line_items).each do |item|
          title = (item['title'] || item[:title]).to_s.strip
          next if title.blank?

          stats[title][:carts] += 1
          stats[title][:units] += (item['quantity'] || item[:quantity]).to_i
          stats[title][:recovered] += 1 if row.converted?
        end
      end
      stats.sort_by { |_title, s| -s[:carts] }.first(limit)
    end

    private

    def percent(part, whole) = whole.to_f.zero? ? 0.0 : (part * 100.0 / whole).round(1)

    def median(values)
      return if values.empty?

      sorted = values.sort
      mid = sorted.size / 2
      sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
    end

    def sort_rows(list, sort)
      case sort
      when 'value' then list.sort_by { |r| -r.checkout.total_price.to_f }
      when 'oldest' then list.sort_by { |r| r.checkout.checkout_created_at }
      else list.sort_by { |r| -r.checkout.checkout_created_at.to_i }
      end
    end

    def build_rows
      checkouts = @client.abandoned_checkouts.includes(:customer).where(checkout_created_at: from..to).to_a
      matcher = OrderMatcher.new(@client, checkouts, window: CONVERSION_WINDOW)
      checkouts.map do |checkout|
        order = matcher.order_for(checkout)
        Row.new(checkout:, order:, stage: stage_for(checkout, order))
      end
    end

    def stage_for(checkout, order)
      bought_at = order&.shopify_creation_date || checkout.completed_at
      notified = checkout.first_notified_at.present? && checkout.skip_reason.blank?
      if bought_at
        return notified && bought_at >= checkout.first_notified_at ? 'converted' : 'organic'
      end
      return 'no_phone' if checkout.phone.blank?
      return 'failed' if checkout.skip_reason.present? || checkout.whatsapp_status == 'failed'
      return checkout.whatsapp_status.presence_in(%w[delivered read]) || 'sent' if notified
      return 'expired' if checkout.checkout_created_at < ProcessCartRecoveryAutomationsJob::FIRST_MESSAGE_MAX_AGE.ago

      'queued'
    end

    # Casa cada checkout com o primeiro pedido do mesmo comprador na janela, com uma consulta só.
    class OrderMatcher
      def initialize(client, checkouts, window:)
        @window = window
        @by_key = Hash.new { |h, k| h[k] = [] }
        return if checkouts.empty?

        first = checkouts.filter_map(&:checkout_created_at).min
        last = checkouts.filter_map(&:checkout_created_at).max
        orders = Order.includes(:customer).where(client_id: client.id, cancelled_at: nil)
                       .where(shopify_creation_date: first..(last + window)).order(:shopify_creation_date)
        orders.each do |order|
          keys_for_order(order).each { |key| @by_key[key] << order }
        end
      end

      def order_for(checkout)
        return if checkout.checkout_created_at.nil?

        start = checkout.checkout_created_at
        limit = start + @window
        keys_for_checkout(checkout).flat_map { |key| @by_key.fetch(key, []) }
                                   .select { |o| o.shopify_creation_date >= start && o.shopify_creation_date <= limit }
                                   .min_by(&:shopify_creation_date)
      end

      private

      def keys_for_order(order)
        customer = order.customer
        return [] unless customer

        [[:customer, customer.id], email_key(customer.email),
         phone_key(customer.phone), phone_key(customer.default_address_phone)].compact.uniq
      end

      def keys_for_checkout(checkout)
        [([:customer, checkout.customer_id] if checkout.customer_id), email_key(checkout.email),
         email_key(checkout.customer&.email), phone_key(checkout.phone)].compact.uniq
      end

      def email_key(email)
        value = email.to_s.strip.downcase
        [:email, value] if value.include?('@')
      end

      def phone_key(phone)
        digits = phone.to_s.gsub(/\D/, '')
        [:phone, digits.last(8)] if digits.length >= 8
      end
    end
  end
end
