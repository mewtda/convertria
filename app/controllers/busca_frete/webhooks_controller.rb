module BuscaFrete
  class WebhooksController < ActionController::Base
    skip_forgery_protection

    def create
      return head :unauthorized unless WebhookSignature.valid?(request.raw_post, request.headers['X-Shopify-Hmac-Sha256'])

      topic = request.headers['X-Shopify-Topic'].to_s
      shop = request.headers['X-Shopify-Shop-Domain'].to_s
      client = Client.find_by(shop_domain: shop)

      case topic
      when 'app/uninstalled'
        client&.update!(status: 'uninstalled', access_token: nil, subscription_gid: nil, uninstalled_at: Time.current)
      when 'app_subscriptions/update'
        BillingSyncJob.perform_later(client.id) if client && client.status != 'uninstalled'
      when 'shop/redact'
        client&.destroy!
      when 'customers/data_request', 'customers/redact'
        # O app não guarda dados pessoais do cliente final (visitante só em hash, CEP sem vínculo).
        Rails.logger.info("[BuscaFrete] #{topic} para #{shop}: nada a fazer")
      end
      head :ok
    end
  end
end
