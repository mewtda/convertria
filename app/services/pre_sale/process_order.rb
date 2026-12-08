module PreSale
  # Um pedido da loja (webhook orders/create, orders/cancelled ou rotina diária): grava cada item de pré-venda,
  # marca o pedido com a tag `pré-venda`, atualiza o vendido das variantes e o metafield que o tema lê.
  # Pode rodar mais de uma vez para o mesmo pedido sem duplicar nada.
  class ProcessOrder
    TAG = 'pré-venda'.freeze

    def self.call(...) = new(...).call

    def initialize(client, order, api: nil)
      @client = client
      @order = order
      @api = api || ShopifyApi.new(client)
    end

    def call
      @order[:cancelled_at] ? cancel : record
    end

    private

    def record
      configs = @client.pre_sale_variants.where(shopify_variant_id: @order[:line_items].filter_map { |i| i[:variant_id] }).index_by(&:shopify_variant_id)
      ordered_on = (@order[:created_at] || Time.current).in_time_zone.to_date
      known = @client.pre_sale_order_items.where(shopify_order_id: @order[:id]).pluck(:shopify_line_item_id).to_set

      created = @order[:line_items].filter_map do |item|
        config = configs[item[:variant_id]]
        next unless config
        next if known.include?(item[:id])
        next unless item[:properties].key?(OrderPayload::PROPERTY) || config.selling?(on: ordered_on)

        @client.pre_sale_order_items.create!(
          pre_sale_variant: config, shopify_order_id: @order[:id], shopify_line_item_id: item[:id], order_name: @order[:name],
          shopify_customer_id: @order.dig(:customer, :id), customer_name: @order.dig(:customer, :name),
          customer_email: @order.dig(:customer, :email), customer_phone: @order.dig(:customer, :phone),
          shopify_variant_id: item[:variant_id], product_title: item[:title], variant_title: item[:variant_title],
          quantity: item[:quantity], arrives_on: config.arrives_on, ordered_at: @order[:created_at],
          total_price: item[:total], currency: @order[:currency]
        )
      rescue ActiveRecord::RecordNotUnique
        nil
      end
      items = @client.pre_sale_order_items.where(shopify_order_id: @order[:id]).includes(:pre_sale_variant).to_a
      return created if items.empty?

      # Também quando o pedido já tinha sido visto: se a tag ou a contagem falharam antes, a nova tentativa completa.
      @api.add_order_tag(@order[:id], TAG)
      refresh(items.map(&:pre_sale_variant))
      created
    end

    def cancel
      items = @client.pre_sale_order_items.where(shopify_order_id: @order[:id], cancelled_at: nil)
      variants = items.includes(:pre_sale_variant).filter_map(&:pre_sale_variant)
      items.update_all(cancelled_at: @order[:cancelled_at], updated_at: Time.current)
      refresh(variants)
      []
    end

    def refresh(variants)
      variants = variants.compact.uniq
      return if variants.empty?

      variants.each(&:recount!)
      @api.write_metafields(variants)
    end
  end
end
