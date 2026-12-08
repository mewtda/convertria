module PreSale
  # Webhook orders/create ou orders/cancelled de uma loja com pré-venda.
  class OrderWebhookJob < ApplicationJob
    queue_as :default
    retry_on StandardError, wait: :polynomially_longer, attempts: 8

    def perform(client_id, order_json)
      client = Client.find_by(id: client_id)
      return unless client&.pre_sale_variants&.exists?

      PreSale::ProcessOrder.call(client, PreSale::OrderPayload.from_rest(JSON.parse(order_json)))
    end
  end
end
