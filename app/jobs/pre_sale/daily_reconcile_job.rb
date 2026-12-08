module PreSale
  # Rede de segurança do webhook: relê os pedidos dos últimos dias das lojas com pré-venda e completa o que faltou.
  class DailyReconcileJob < ApplicationJob
    queue_as :default

    LOOKBACK = 3.days

    def perform
      Client.where(id: PreSaleVariant.select(:client_id)).find_each do |client|
        next unless client.shopify_configured?

        api = PreSale::ShopifyApi.new(client)
        api.orders_since(LOOKBACK.ago).each { |order| PreSale::ProcessOrder.call(client, order, api:) }
        # A data de chegada passou: o metafield deixa de dizer que está ativa.
        api.write_metafields(client.pre_sale_variants.active.to_a)
      rescue StandardError => e
        Rails.logger.error("[PreSale::DailyReconcileJob] cliente #{client.id}: #{e.class} #{e.message}")
      end
    end
  end
end
