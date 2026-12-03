module OrderConfirmations
  # A cada 5 minutos: busca na Shopify os pedidos que mudaram, agenda as mensagens dos que tiveram o pagamento
  # aprovado, cancela as dos pedidos cancelados e envia as que chegaram no horário.
  # Se a Shopify não responder, não envia nada na rodada (o pedido pode ter sido cancelado).
  class ProcessJob < ApplicationJob
    queue_as :default

    OVERLAP = 15.minutes
    MAX_LOOKBACK = 24.hours

    def perform
      expire_late
      Automation.running.order_confirmation.joins(:client).where(clients: { active: true }).find_each do |automation|
        process(automation) if automation.client.shopify_configured?
      rescue StandardError => e
        Rails.logger.error "[OrderConfirmations::Process] automação #{automation.id}: #{e.class} #{e.message}"
      end
    end

    private

    def expire_late
      OrderConfirmationDelivery.pending.where(scheduled_at: ...OrderConfirmationDelivery::MAX_LATENESS.ago).find_each do |delivery|
        delivery.update!(status: 'expired', error_message: delivery.error_message || 'Não foi enviada em até 24 horas do horário previsto')
      end
    end

    def process(automation)
      started_at = Time.current
      since = [(automation.orders_checked_at || automation.activated_at || started_at) - OVERLAP, MAX_LOOKBACK.ago].max
      PaidOrders.new(automation.client).since(since).each { |order| handle(automation, order) }
      automation.update_columns(orders_checked_at: started_at)

      due = OrderConfirmationDelivery.due.joins(:order_confirmation_message)
                                     .where(order_confirmation_messages: { automation_id: automation.id })
      due.pluck(:id).each { |id| SendJob.perform_later(id) }
    end

    def handle(automation, order)
      return cancel(automation, order) if order.cancelled
      return unless eligible?(automation, order)

      automation.order_confirmation_messages.each do |message|
        next if order.confirmed_at < message.created_at

        schedule(automation, message, order)
      end
    end

    # Venda na loja física (PDV) fica de fora: a peça já saiu com o cliente.
    def eligible?(automation, order)
      order.paid && !order.pos && automation.activated_at.present? &&
        order.created_at >= automation.activated_at &&
        order.created_at >= automation.start_date.beginning_of_day &&
        order.confirmed_at >= MAX_LOOKBACK.ago && allowed_by_test_mode?(automation, order)
    end

    def allowed_by_test_mode?(automation, order)
      return true unless automation.test_mode?

      phone = Whatsapp::Phone.normalize(automation.test_phone)
      (automation.test_email.present? && order.email.to_s.casecmp?(automation.test_email.strip)) ||
        (phone.present? && Whatsapp::Phone.normalize(order.phone) == phone)
    end

    def schedule(automation, message, order)
      contact = message.email? ? order.email : order.phone
      delivery = message.deliveries.create_or_find_by!(shopify_order_id: order.shopify_order_id) do |d|
        d.assign_attributes(
          client: automation.client, channel: message.channel, order_number: order.number, first_name: order.first_name,
          email: order.email, phone: order.phone, total_price: order.total_price, confirmed_at: order.confirmed_at,
          scheduled_at: order.confirmed_at + message.delay_minutes.minutes
        )
        d.assign_attributes(status: 'failed', error_message: "Pedido sem #{message.email? ? 'e-mail' : 'telefone'}") if contact.blank?
      end
      delivery
    end

    def cancel(automation, order)
      automation.client.order_confirmation_deliveries.pending.where(shopify_order_id: order.shopify_order_id)
                .update_all(status: 'cancelled', error_message: 'Pedido cancelado ou reembolsado', updated_at: Time.current)
    end
  end
end
