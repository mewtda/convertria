module OrderConfirmations
  # Inscreve nas novidades (marketing por e-mail da Shopify) quem tocou no botão da mensagem. Sem id, tenta de novo
  # os pendentes: por exemplo, quando o app da loja ainda não tem a permissão write_customers.
  class SubscribeJob < ApplicationJob
    queue_as :default

    RETRY_FOR = 30.days

    def perform(delivery_id = nil)
      scope = OrderConfirmationDelivery.where(newsletter_status: 'pending')
      return scope.where(clicked_at: RETRY_FOR.ago..).pluck(:id).each { |id| self.class.perform_later(id) } if delivery_id.nil?

      delivery = scope.find_by(id: delivery_id)
      delivery&.with_lock { subscribe(delivery) if delivery.newsletter_status == 'pending' }
    end

    private

    def subscribe(delivery)
      result = Newsletter.new(delivery).call
      delivery.update!(newsletter_status: result, newsletter_error: nil)
    rescue StandardError => e
      delivery.update!(newsletter_error: e.message.first(250))
      Rails.logger.warn "[OrderConfirmations::Subscribe] envio #{delivery.id}: #{e.class}"
    end
  end
end
