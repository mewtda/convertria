module Webhooks
  # Webhooks de pedido do app próprio de cada loja (assinados pela pré-venda), com HMAC do secret desse app.
  class ShopifyController < ActionController::API
    MAX_BYTES = 2.megabytes
    TOPICS = %w[orders/create orders/cancelled].freeze

    def create
      client = Client.find_by(shopify_shop_url: request.headers['X-Shopify-Shop-Domain'].to_s.presence || '-')
      return head :unauthorized unless client&.shopify_api_secret.present? && valid_hmac?(client.shopify_api_secret)

      PreSale::OrderWebhookJob.perform_later(client.id, raw_body) if TOPICS.include?(request.headers['X-Shopify-Topic'])
      head :ok
    end

    private

    def raw_body = @raw_body ||= request.body.read(MAX_BYTES + 1).to_s

    def valid_hmac?(secret)
      expected = Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', secret, raw_body))
      ActiveSupport::SecurityUtils.secure_compare(expected, request.headers['X-Shopify-Hmac-Sha256'].to_s)
    end
  end
end
