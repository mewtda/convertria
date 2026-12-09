module PreSale
  # Números da pré-venda de uma loja, com filtros: período do pedido (de/ate), produto, status do item
  # (validos/cancelados/todos), data de chegada e atendimento (pendentes/atendidos/nao_atendidos). Usado nas telas de Vendas e Relatórios e nas planilhas.
  class Report
    STATUSES = %w[validos cancelados todos].freeze
    OUTCOME_FILTERS = { 'pendentes' => nil, 'atendidos' => 'atendido', 'nao_atendidos' => 'nao_atendido' }.freeze

    attr_reader :filters

    def initialize(client, params = {})
      @client = client
      @filters = {
        de: parse_date(params[:de]), ate: parse_date(params[:ate]),
        produto: params[:produto].presence&.to_i, chegada: parse_date(params[:chegada]),
        status: params[:status].presence_in(STATUSES) || 'validos',
        atendimento: params[:atendimento].presence_in(OUTCOME_FILTERS.keys)
      }
    end

    def items
      scope = filtered_items
      scope = scope.where(cancelled_at: nil) if @filters[:status] == 'validos'
      scope = scope.where.not(cancelled_at: nil) if @filters[:status] == 'cancelados'
      scope.order(ordered_at: :desc, id: :desc)
    end

    # Todos os filtros menos o de status (os números separam válidos e cancelados). Sem `by_outcome`, ignora
    # também o de atendimento (para contar pendentes, atendidos e não atendidos).
    def filtered_items(by_outcome: true)
      scope = @client.pre_sale_order_items
      scope = scope.where(ordered_at: @filters[:de].in_time_zone.beginning_of_day..) if @filters[:de]
      scope = scope.where(ordered_at: ..@filters[:ate].in_time_zone.end_of_day) if @filters[:ate]
      scope = scope.where(arrives_on: @filters[:chegada]) if @filters[:chegada]
      scope = scope.where(shopify_variant_id: variant_ids_of(@filters[:produto])) if @filters[:produto]
      scope = scope.where(outcome: OUTCOME_FILTERS[@filters[:atendimento]]) if by_outcome && @filters[:atendimento]
      scope
    end

    def summary
      valid = filtered_items.where(cancelled_at: nil)
      { unidades: valid.sum(:quantity), pedidos: valid.distinct.count(:shopify_order_id),
        clientes: valid.distinct.count(Arel.sql('COALESCE(customer_email, shopify_customer_id::text)')),
        faturamento: valid.sum(:total_price).to_f, canceladas: filtered_items.where.not(cancelled_at: nil).sum(:quantity),
        moeda: valid.where.not(currency: nil).pick(:currency) || 'BRL',
        atendimento: outcome_counts }
    end

    # Cada variante configurada, com o que vendeu dentro dos filtros.
    def by_variant
      sold = filtered_items.where(cancelled_at: nil).group(:shopify_variant_id).pluck(:shopify_variant_id, Arel.sql('SUM(quantity)'), Arel.sql('SUM(total_price)')).to_h { |id, qty, total| [id, [qty.to_i, total.to_f]] }
      variants = @client.pre_sale_variants.order(:product_title, :variant_title)
      variants = variants.where(shopify_product_id: @filters[:produto]) if @filters[:produto]
      variants.map do |v|
        qty, total = sold.fetch(v.shopify_variant_id, [0, 0.0])
        { produto: v.product_title, variante: v.variant_title, produto_id: v.shopify_product_id, quantidade: v.quantity,
          vendidas_total: v.sold, restantes: v.remaining, vendidas_periodo: qty, faturamento: total,
          chega_em: v.arrives_on.iso8601, dias: (v.arrives_on - Date.current).to_i, status: status_of(v),
          percentual: v.quantity.positive? ? (v.sold * 100.0 / v.quantity).round : 0 }
      end
    end

    # O que precisa ficar pronto em cada data de chegada (só itens válidos).
    def by_arrival
      filtered_items.where(cancelled_at: nil).group(:arrives_on).order(:arrives_on)
           .pluck(:arrives_on, Arel.sql('SUM(quantity)'), Arel.sql('COUNT(DISTINCT shopify_order_id)'),
                  Arel.sql('COUNT(DISTINCT COALESCE(customer_email, shopify_customer_id::text))'))
           .map { |date, units, orders, customers| { chega_em: date.iso8601, unidades: units.to_i, pedidos: orders, clientes: customers } }
    end

    def products
      @client.pre_sale_variants.distinct.order(:product_title).pluck(:shopify_product_id, :product_title).map { |id, title| { id:, title: } }
    end

    def self.status_label(item) = item.cancelled_at ? 'Cancelado' : 'Válido'

    private

    # Pedidos válidos em cada situação de atendimento.
    def outcome_counts
      valid = filtered_items(by_outcome: false).where(cancelled_at: nil)
      OUTCOME_FILTERS.transform_values { |outcome| valid.where(outcome:).distinct.count(:shopify_order_id) }
    end

    def status_of(variant)
      return 'Ativa' if variant.selling?
      return 'Esgotada' if variant.quantity.positive? && variant.sold >= variant.quantity
      return 'Chegou' if variant.active? && variant.arrives_on < Date.current

      'Encerrada'
    end

    def variant_ids_of(product_id) = @client.pre_sale_variants.where(shopify_product_id: product_id).select(:shopify_variant_id)

    def parse_date(value)
      Date.iso8601(value.to_s) if value.present?
    rescue Date::Error
      nil
    end
  end
end
