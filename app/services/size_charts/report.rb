module SizeCharts
  # Relatório do provador de tamanho num período: funil (abriu → recebeu tamanho → selecionou → comprou →
  # comprou o tamanho recomendado), uso por dia, produtos mais abertos, tamanhos recomendados x comprados,
  # acerto (comprou o recomendado, maior ou menor), devoluções e o perfil de quem usa.
  #
  # Compra = evento purchase, gravado quando o pedido chega com o atributo _size_finder do carrinho
  # (ver PurchaseTracker); pedidos cancelados ficam de fora.
  class Report
    PRESETS = Sales::ProductAbc::PRESETS
    DEFAULT_PRESET = '30'.freeze
    FIT_LABELS = { 1 => 'Muito justo', 2 => 'Justo', 3 => 'Normal', 4 => 'Folgado', 5 => 'Muito folgado' }.freeze
    AGE_BANDS = { '16–24' => 16..24, '25–34' => 25..34, '35–44' => 35..44, '45–54' => 45..54, '55+' => 55..200 }.freeze

    ProductRow = Struct.new(:key, :name, :image_url, :handle, :opens, :recommendations, :selects, :units, :orders, :matched,
                            :top_size, :above, keyword_init: true) do
      def match_rate = units.positive? ? matched * 100.0 / units : nil
      def conversion = opens.positive? ? orders * 100.0 / opens : nil
    end

    attr_reader :client, :from, :to, :preset

    def initialize(client:, preset: nil, from: nil, to: nil)
      @client = client
      @from, @to, @preset = Sales::ProductAbc.period_for(preset.presence || (DEFAULT_PRESET unless from && to), from:, to:)
    end

    def days = (to - from).to_i + 1

    def counts
      @counts ||= events.where(kind: %w[open recommend select]).group(:kind).count
    end

    def opens = counts['open'].to_i
    def recommendations = counts['recommend'].to_i
    def selects = counts['select'].to_i
    def purchase_orders = purchases.map(&:order_id).uniq.size
    def units = purchases.sum { |p| p.quantity.to_i }
    def matched_units = purchases.select { |p| p.size == p.recommended_size }.sum { |p| p.quantity.to_i }
    def match_rate = units.positive? ? matched_units * 100.0 / units : nil
    def any? = opens.positive? || purchases.any?

    def funnel
      [['Abriram a tabela', opens], ['Receberam um tamanho', recommendations], ['Selecionaram o tamanho', selects],
       ['Compraram (pedidos)', purchase_orders], ['No tamanho recomendado (peças)', matched_units]]
    end

    # Comprou o recomendado, um maior ou um menor (pela ordem dos tamanhos na tabela).
    def accuracy
      @accuracy ||= purchases.each_with_object(Hash.new(0)) do |p, totals|
        totals[direction(p)] += p.quantity.to_i
      end
    end

    # Pedidos com reembolso (troca/devolução) entre os que compraram o recomendado e os que compraram outro.
    def refunds
      @refunds ||= begin
        refunded = client.refunds.where(order_id: purchases.map(&:order_id).uniq).distinct.pluck(:order_id).to_set
        groups = purchases.group_by { |p| p.size == p.recommended_size ? :matched : :other }
        groups.transform_values do |list|
          ids = list.map(&:order_id).uniq
          { orders: ids.size, refunded: ids.count { |id| refunded.include?(id) } }
        end
      end
    end

    def daily
      @daily ||= begin
        dates = (from..to).to_a
        grouped = events.where(kind: %w[open recommend]).group(:kind).group(day_sql).count
        bought = purchases.group_by { |p| p.created_at.in_time_zone(zone).to_date }.transform_values { |l| l.map(&:order_id).uniq.size }
        { labels: dates.map { |d| d.strftime('%d/%m') },
          opens: dates.map { |d| grouped[['open', d]].to_i },
          recommendations: dates.map { |d| grouped[['recommend', d]].to_i },
          purchases: dates.map { |d| bought[d].to_i } }
      end
    end

    # Tamanhos recomendados x comprados, na ordem da tabela.
    def sizes
      @sizes ||= begin
        recommended = events.where(kind: 'recommend').where.not(size: nil).group(:size).count
        bought = purchases.each_with_object(Hash.new(0)) { |p, h| h[p.size] += p.quantity.to_i }
        order = size_order
        keys = (recommended.keys | bought.keys).sort_by { |s| [order.fetch(s, 999), s.to_s] }
        { labels: keys, recommended: keys.map { |s| recommended[s].to_i }, bought: keys.map { |s| bought[s].to_i } }
      end
    end

    # Recomendações em que a pessoa passou do maior tamanho da peça (falta tamanho maior) ou ficou abaixo do menor.
    def edges
      @edges ||= events.where(kind: 'recommend').group(Arel.sql("inputs->>'edge'")).count.transform_keys(&:to_s)
    end

    def products
      @products ||= begin
        rows = Hash.new { |h, k| h[k] = { opens: 0, recommendations: 0, selects: 0, sizes: Hash.new(0), above: 0, handle: nil } }
        handle_ids = events.where.not(shopify_product_id: nil).where.not(product_handle: nil).distinct.pluck(:product_handle, :shopify_product_id).to_h
        key = ->(pid, handle) { pid.presence || handle_ids[handle] || "h:#{handle}" }

        events.where(kind: %w[open recommend select])
              .group(:shopify_product_id, :product_handle, :kind, :size, Arel.sql("inputs->>'edge'")).count
              .each do |(pid, handle, kind, size, edge), n|
          row = rows[key.call(pid, handle)]
          row[:handle] ||= handle
          case kind
          when 'open' then row[:opens] += n
          when 'select' then row[:selects] += n
          else
            row[:recommendations] += n
            row[:sizes][size] += n if size
            row[:above] += n if edge == 'above'
          end
        end
        purchases.each do |p|
          row = rows[key.call(p.shopify_product_id, p.product_handle)]
          row[:handle] ||= p.product_handle
          (row[:units] ||= 0)
          row[:units] += p.quantity.to_i
          (row[:orders] ||= Set.new) << p.order_id
          row[:matched] = row[:matched].to_i + (p.size == p.recommended_size ? p.quantity.to_i : 0)
        end

        catalog = Product.where(client_id: client.id, shopify_product_id: rows.keys).group(:shopify_product_id)
                         .pluck(:shopify_product_id, Arel.sql('MAX(shopify_product_name)'), Arel.sql('MAX(image_url)'))
                         .to_h { |id, name, image| [id, [name, image]] }
        rows.map do |k, r|
          name, image = catalog[k]
          ProductRow.new(key: k, name: name || r[:handle].to_s.tr('-', ' ').capitalize.presence || 'Produto', image_url: image,
                         handle: r[:handle], opens: r[:opens], recommendations: r[:recommendations], selects: r[:selects],
                         units: r[:units].to_i, orders: r[:orders]&.size.to_i, matched: r[:matched].to_i,
                         top_size: r[:sizes].max_by { |_, n| n }&.first, above: r[:above])
        end.sort_by { |r| [-r.opens, -r.recommendations, -r.units] }
      end
    end

    # Quem usa: caimento preferido, idade, altura/peso médios e quantos informam as próprias medidas.
    def profile
      @profile ||= begin
        inputs = events.where(kind: 'recommend').pluck(:inputs)
        heights = inputs.map { |i| i['height'].to_i }.select { |v| v.between?(120, 220) }
        weights = inputs.map { |i| i['weight'].to_i }.select { |v| v.between?(30, 250) }
        ages = inputs.map { |i| i['age'].to_i }.select(&:positive?)
        { total: inputs.size,
          fit: FIT_LABELS.to_h { |value, label| [label, inputs.count { |i| i['fit'].to_i == value }] },
          ages: AGE_BANDS.transform_values { |range| ages.count { |a| range.cover?(a) } },
          height: heights.any? ? (heights.sum.to_f / heights.size).round : nil,
          weight: weights.any? ? (weights.sum.to_f / weights.size).round : nil,
          known: inputs.count { |i| i['known'] == true } }
      end
    end

    private

    def zone = ActiveSupport::TimeZone[Sales::LocalDate::TIME_ZONE]
    def time_range = zone.local(from.year, from.month, from.day)..zone.local(to.year, to.month, to.day).end_of_day
    def events = client.size_chart_events.where(created_at: time_range)

    def day_sql = Arel.sql(Sales::LocalDate.sql('size_chart_events.created_at'))

    def purchases
      @purchases ||= events.where(kind: 'purchase').joins(:order).merge(Order.not_cancelled).includes(:size_chart).to_a
    end

    def size_order
      @size_order ||= client.size_charts.flat_map(&:sizes).each_with_index.each_with_object({}) { |(s, i), h| h[s] ||= i }
    end

    def direction(purchase)
      return :matched if purchase.size == purchase.recommended_size

      sizes = purchase.size_chart&.sizes.to_a
      bought = sizes.index(purchase.size)
      recommended = sizes.index(purchase.recommended_size)
      return :other unless bought && recommended

      bought > recommended ? :bigger : :smaller
    end
  end
end
