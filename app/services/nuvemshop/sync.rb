module Nuvemshop
  # Busca na API e grava pelo Importer. Sem updated_since traz o histórico inteiro (primeira
  # conexão); com ele, só o que mudou desde então (rotina de segurança além dos webhooks).
  class Sync
    WEBHOOK_EVENTS = %w[
      order/created order/updated order/paid order/cancelled order/fulfilled
      customer/created customer/updated
      product/created product/updated product/deleted
      app/uninstalled
    ].freeze

    def initialize(client, api: Api.for(client))
      @client = client
      @api = api
      @importer = Importer.new(client)
    end

    def run(updated_since: nil)
      started_at = Time.current
      filter = updated_since ? { updated_at_min: updated_since.utc.iso8601 } : {}

      products = sync_products(filter)
      customers = sync_customers(filter)
      orders = sync_orders(filter)

      @client.update!(nuvemshop_synced_at: started_at)
      { products:, customers:, orders: }
    end

    def sync_orders(filter = {})
      count = 0
      @api.each_batch('orders', filter) do |batch|
        batch.each { |order| safely("pedido #{order['id']}") { @importer.import_order(order) && count += 1 } }
      end
      count
    end

    def sync_customers(filter = {})
      count = 0
      @api.each_batch('customers', filter) do |batch|
        batch.each { |customer| safely("cliente #{customer['id']}") { @importer.import_customer(customer) && count += 1 } }
      end
      count
    end

    def sync_products(filter = {})
      count = 0
      @api.each_batch('products', filter) do |batch|
        batch.each { |product| safely("produto #{product['id']}") { @importer.import_product(product) && count += 1 } }
      end
      count
    end

    # Cadastra na loja os webhooks que faltam, todos apontando para webhook_url.
    def register_webhooks(webhook_url)
      existing = Array(@api.get('webhooks')).filter_map { |w| w['event'] if w['url'] == webhook_url }
      (WEBHOOK_EVENTS - existing).each { |event| @api.post('webhooks', { event:, url: webhook_url }) }
    end

    private

    def safely(label)
      yield
    rescue StandardError => e
      Rails.logger.error("[Nuvemshop::Sync] #{@client.name}: #{label}: #{e.class} #{e.message}")
    end
  end
end
