module SizeCharts
  # Registra a compra de produtos que passaram pelo provador de tamanho. O script da loja grava no carrinho o
  # atributo _size_finder = { "id do produto" => [tamanho recomendado, id da tabela, handle] }; aqui cada item
  # do pedido desses produtos vira um evento purchase com o tamanho comprado (da variação) e o recomendado.
  # Roda a cada atualização do pedido; o índice único (pedido, produto, tamanho) evita duplicar.
  class PurchaseTracker
    def initialize(client:, order:, line_items:, note_attributes:)
      @client = client
      @order = order
      @line_items = Array(line_items)
      @raw = note_attributes[SizeChartEvent::CART_ATTRIBUTE]
    end

    def call
      return if attribution.empty?

      @line_items.each do |item|
        recommended, chart_id, handle = attribution[item['product_id'].to_s]
        next if recommended.blank?

        chart = charts[chart_id.to_i]
        event = @client.size_chart_events.find_or_initialize_by(
          kind: 'purchase', order: @order, shopify_product_id: item['product_id'].to_s, size: bought_size(item, chart, recommended)
        )
        event.assign_attributes(size_chart: chart, recommended_size: recommended.to_s.first(40), product_handle: handle.to_s.first(200).presence,
                                quantity: item['quantity'].to_i, created_at: event.created_at || @order.shopify_creation_date || Time.current)
        event.save! if event.changed?
      end
    end

    private

    def attribution
      @attribution ||= begin
        parsed = @raw.present? ? JSON.parse(@raw) : {}
        parsed.is_a?(Hash) ? parsed.transform_values { |v| Array(v) } : {}
      rescue JSON::ParserError
        {}
      end
    end

    def charts
      @charts ||= @client.size_charts.where(id: attribution.values.map { |v| v[1].to_i }).index_by(&:id)
    end

    # O tamanho é a parte da variação ("Preto / M") que está na tabela; sem tabela, a que bate com o recomendado
    # ou a última parte.
    def bought_size(item, chart, recommended)
      parts = item['variant_title'].to_s.split(' / ').map(&:strip).compact_blank
      sizes = chart&.sizes.to_a
      (parts & sizes).first || parts.find { |p| p == recommended } || parts.last || recommended.to_s
    end
  end
end
