module Inventory
  # Previsão de estoque por variação (cor/tamanho) a partir do histórico de pedidos da loja.
  #
  # Para cada variação:
  # 1. Vendas por semana nas últimas 104 semanas (pedidos não cancelados).
  # 2. Ritmo de venda (peças/semana): mistura da suavização exponencial das últimas 26 semanas (alfa 0,3), da
  #    média das últimas 4 e das últimas 12 semanas — pesa mais o recente sem ficar refém de uma semana fora
  #    da curva. Produto novo (menos de 8 semanas vendendo) usa a média desde a primeira venda.
  # 3. Sazonalidade da loja: no ano passado, quanto a loja vendeu na janela que vem agora (prazo de reposição +
  #    cobertura) em relação às 12 semanas antes dela. Ex.: novembro vende 40% a mais que set/out → ×1,4.
  #    Só com 60+ semanas de histórico; limitada entre 0,6 e 2.
  # 4. Demanda prevista = ritmo × sazonalidade × (prazo de reposição + dias de cobertura).
  # 5. Estoque de segurança = z × desvio padrão semanal × √(semanas da janela); z pela curva ABC do produto
  #    (A 1,65 ≈ 95% de chance de não faltar, B 1,28 ≈ 90%, C 0,84 ≈ 80%).
  # 6. Comprar = demanda + segurança − estoque atual (arredondado para cima, nunca negativo).
  #
  # Situação: ruptura (sem estoque e vendendo), comprar já (acaba antes da reposição chegar), atenção (acaba
  # antes do fim da cobertura), ok, excesso (estoque para mais de 180 dias) e parado (estoque sem venda há 90 dias).
  class StockForecast
    WEEKS = 104
    SES_WEEKS = 26
    ALPHA = 0.3
    Z = { 'A' => 1.65, 'B' => 1.28, 'C' => 0.84 }.freeze
    Z_DEFAULT = 0.84
    EXCESS_DAYS = 180
    STATUSES = {
      'ruptura' => { label: 'Ruptura', hint: 'Sem estoque e vendendo', tone: 'down', rank: 0 },
      'comprar' => { label: 'Comprar já', hint: 'Acaba antes da reposição chegar', tone: 'down', rank: 1 },
      'atencao' => { label: 'Atenção', hint: 'Acaba antes do fim da cobertura', tone: 'warn', rank: 2 },
      'ok' => { label: 'Ok', hint: 'Estoque cobre o período', tone: 'up', rank: 3 },
      'excesso' => { label: 'Excesso', hint: "Estoque para mais de #{EXCESS_DAYS} dias", tone: 'neutral', rank: 4 },
      'parado' => { label: 'Parado', hint: 'Com estoque e sem venda há 90 dias', tone: 'neutral', rank: 5 }
    }.freeze
    COVER_OPTIONS = [15, 30, 45, 60, 90].freeze
    DEFAULT_COVER = 30
    DEFAULT_LEAD = 15

    Variant = Struct.new(:product, :stock, :weekly, :season, :daily, :demand, :safety, :suggest, :cover_days, :status,
                         :sold_4w, :sold_12w, :sold_52w, :trend, :curve, keyword_init: true) do
      def name = [product.option1, product.option2, product.option3].compact_blank.join(' / ').presence || product.sku.to_s
      def cost = product.cost.to_f.positive? ? product.cost.to_f : nil
      def investment = cost ? suggest * cost : 0
      def stock_value = cost ? [stock.to_i, 0].max * cost : 0
      def runs_out_on = cover_days&.finite? ? Time.zone.today + cover_days.floor : nil
    end

    Group = Struct.new(:key, :name, :image_url, :curve, :variants, keyword_init: true) do
      def stock = variants.sum { |v| v.stock.to_i.clamp(0, nil) }
      def suggest = variants.sum(&:suggest)
      def demand = variants.sum(&:demand)
      def weekly = variants.sum(&:weekly)
      def sold_12w = variants.sum(&:sold_12w)
      def investment = variants.sum(&:investment)
      def status = variants.min_by { |v| STATUSES[v.status][:rank] }.status
      def cover_days = weekly.positive? ? stock / (weekly / 7.0) : Float::INFINITY
      def missing_cost? = suggest.positive? && variants.any? { |v| v.suggest.positive? && v.cost.nil? }
    end

    attr_reader :client, :cover, :lead, :today

    def initialize(client:, cover: nil, lead: nil, today: Time.zone.today)
      @client = client
      @cover = cover.to_i.positive? ? cover.to_i.clamp(7, 180) : DEFAULT_COVER
      @lead = lead.to_s =~ /\A\d+\z/ ? lead.to_i.clamp(0, 180) : DEFAULT_LEAD
      @today = today
    end

    def horizon = cover + lead
    def synced_at = client.inventory_synced_at
    def stock_known? = products.any? { |p| !p.inventory_quantity.nil? }

    def variants
      @variants ||= products.filter_map { |product| forecast(product) }
    end

    def groups
      @groups ||= variants.group_by { |v| v.product.shopify_product_id || "id:#{v.product.id}" }.map do |key, list|
        first = list.first.product
        Group.new(key:, name: first.shopify_product_name.presence || first.sku, image_url: first.image_url, curve: list.first.curve,
                  variants: list.sort_by { |v| [STATUSES[v.status][:rank], -v.suggest] })
      end.sort_by { |g| [STATUSES[g.status][:rank], -g.suggest, -g.weekly] }
    end

    def summary
      @summary ||= STATUSES.keys.index_with { |status| variants.count { |v| v.status == status } }
    end

    def units_to_buy = variants.sum(&:suggest)
    def investment = variants.sum(&:investment)
    def idle_value = variants.select { |v| %w[parado excesso].include?(v.status) }.sum(&:stock_value)
    def demand = variants.sum(&:demand)

    # Fator de sazonalidade da janela que vem (prazo + cobertura), pelo ano passado da loja.
    def season
      @season ||= begin
        totals = store_weekly
        window = (horizon / 7.0).ceil.clamp(1, 26)
        history = totals.rindex(&:positive?).to_i + 1
        if history < 60
          1.0
        else
          upcoming = totals[(52 - window)...52].sum / window.to_f
          before = totals[52...64].sum / 12.0
          before.positive? ? (upcoming / before).clamp(0.6, 2.0).round(2) : 1.0
        end
      end
    end

    # Vendas da loja por semana (últimas 26, da mais antiga para a mais recente) e a previsão das próximas.
    def chart
      totals = store_weekly
      past = totals.first(26).reverse
      weeks_ahead = (horizon / 7.0).ceil.clamp(1, 26)
      weekly = variants.sum(&:weekly) * season
      labels = (-25..weeks_ahead).map { |i| (today + (i * 7)).strftime('%d/%m') }
      { labels:, actual: past + Array.new(weeks_ahead, nil),
        forecast: Array.new(25, nil) + [past.last] + Array.new(weeks_ahead, weekly.round(1)),
        statuses: STATUSES.keys.map { |s| STATUSES[s][:label] }, status_counts: STATUSES.keys.map { |s| summary[s] } }
    end

    private

    def products
      @products ||= Product.where(client_id: client.id)
                           .where(product_status: [nil, 'active'])
                           .where(inventory_tracked: true)
                           .to_a
    end

    def forecast(product)
      weeks = weekly_sales.fetch(product.id) { Array.new(WEEKS, 0) }
      stock = product.inventory_quantity
      sold_52w = weeks.first(52).sum
      return if sold_52w.zero? && stock.to_i <= 0

      age = (weeks.rindex(&:positive?) || -1) + 1 # semanas desde a primeira venda
      weekly = rate(weeks, age)
      curve = curves[product.shopify_product_id]
      daily = weekly / 7.0 * season
      demand = daily * horizon
      sigma = deviation(weeks.first([[age, SES_WEEKS].min, 4].max))
      safety = Z.fetch(curve, Z_DEFAULT) * sigma * Math.sqrt(horizon / 7.0)
      safety = 0 if weekly.zero?
      suggest = stock.nil? ? 0 : [(demand + safety - stock).ceil, 0].max
      cover_days = if stock.nil? then nil
                   elsif daily.positive? then [stock, 0].max / daily
                   else Float::INFINITY
                   end

      Variant.new(product:, stock:, weekly:, season:, daily:, demand: demand.round(1), safety: safety.round(1), suggest:, cover_days:,
                  status: status_for(stock, daily, cover_days, weeks), sold_4w: weeks.first(4).sum, sold_12w: weeks.first(12).sum,
                  sold_52w:, trend: trend(weeks), curve:)
    end

    def rate(weeks, age)
      return 0.0 if age.zero?
      return weeks.first(age).sum / age.to_f if age < 8

      recent = weeks.first([age, SES_WEEKS].min).reverse
      level = recent.first(4).sum / 4.0
      recent.drop(4).each { |units| level = (ALPHA * units) + ((1 - ALPHA) * level) }
      last12 = [age, 12].min
      (0.5 * level) + (0.3 * weeks.first(4).sum / 4.0) + (0.2 * weeks.first(last12).sum / last12)
    end

    def deviation(values)
      return 0.0 if values.size < 2

      mean = values.sum / values.size.to_f
      Math.sqrt(values.sum { |v| (v - mean)**2 } / (values.size - 1))
    end

    # Últimas 4 semanas x média das 12: subindo, estável ou caindo.
    def trend(weeks)
      base = weeks.first(12).sum / 12.0
      return nil unless base.positive?

      ((weeks.first(4).sum / 4.0) / base - 1) * 100
    end

    def status_for(stock, daily, cover_days, weeks)
      return 'ok' if stock.nil?
      return 'ruptura' if stock <= 0 && daily.positive?
      return 'parado' if stock.positive? && weeks.first(13).sum.zero?
      return 'comprar' if cover_days < lead
      return 'atencao' if cover_days < horizon
      return 'excesso' if cover_days > EXCESS_DAYS

      'ok'
    end

    def curves
      @curves ||= Sales::ProductAbc.new(client:, preset: '90').curve_by_product_id
    end

    # { products.id => [peças semana 0 (mais recente), semana 1, ...] }. Item sem product_id acha a variação pelo SKU.
    def weekly_sales
      @weekly_sales ||= sales_rows.each_with_object({}) do |(product_id, week, units), result|
        next unless product_id && week.to_i.between?(0, WEEKS - 1)

        (result[product_id] ||= Array.new(WEEKS, 0))[week.to_i] += units.to_i
      end
    end

    def store_weekly
      @store_weekly ||= sales_rows.each_with_object(Array.new(WEEKS, 0)) do |(_, week, units), totals|
        totals[week.to_i] += units.to_i if week.to_i.between?(0, WEEKS - 1)
      end
    end

    PRODUCT_JOIN = <<~SQL.squish.freeze
      LEFT JOIN LATERAL (
        SELECT p.id FROM products p
        WHERE p.client_id = orders.client_id
          AND (p.id = order_items.product_id OR (order_items.product_id IS NULL AND p.sku = order_items.sku))
        ORDER BY (p.id = order_items.product_id) DESC, p.id
        LIMIT 1
      ) variant ON TRUE
    SQL

    def sales_rows
      @sales_rows ||= begin
        now = zone.local(today.year, today.month, today.day).end_of_day
        week = ActiveRecord::Base.sanitize_sql_array(['FLOOR(EXTRACT(EPOCH FROM (?::timestamp - orders.shopify_creation_date)) / 604800)', now.utc])
        OrderItem.joins(:order).joins(PRODUCT_JOIN)
                 .merge(Order.not_cancelled.where(client_id: client.id, shopify_creation_date: (now - WEEKS.weeks)..now))
                 .where(canceled: [false, nil])
                 .group(Arel.sql('variant.id'), Arel.sql(week))
                 .pluck(Arel.sql('variant.id'), Arel.sql(week), Arel.sql('SUM(order_items.quantity)'))
      end
    end

    def zone = ActiveSupport::TimeZone[Sales::LocalDate::TIME_ZONE]
  end
end
