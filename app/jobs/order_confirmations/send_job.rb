module OrderConfirmations
  # Envia uma mensagem de pedido confirmado. Falha temporária (limite diário, Meta ou SES fora do ar) deixa
  # pendente para a próxima rodada, com o motivo no relatório; recusa definitiva marca como falha.
  class SendJob < ApplicationJob
    queue_as :default

    # manual: reenvio pedido na tela, vale mesmo com a automação desligada.
    def perform(delivery_id, manual = false)
      delivery = OrderConfirmationDelivery.find_by(id: delivery_id)
      delivery&.with_lock { deliver(delivery, manual) if delivery.pending? }
    end

    private

    def deliver(delivery, manual)
      message = delivery.order_confirmation_message
      return delivery.update!(status: 'cancelled', error_message: 'A mensagem foi removida da automação') unless message

      automation = message.automation
      unless manual
        return unless automation.running?

        if delivery.confirmed_at < automation.activated_at
          return delivery.update!(status: 'cancelled', error_message: 'Pedido anterior à última ativação da automação')
        end
      end
      delivery.channel == 'email' ? send_email(delivery, message) : send_whatsapp(delivery, message)
    end

    def send_email(delivery, message)
      client = delivery.client
      return fail!(delivery, 'E-mail na lista de recusa da loja') if EmailSuppression.suppressed?(client, delivery.email)
      return postpone(delivery, 'Nenhum domínio de e-mail verificado') if client.tools_email_domain.blank?
      return postpone(delivery, 'Limite diário de e-mails atingido') if Billing::Usage.new(client).limit_reached?('email')

      email = Email.new(client, message, first_name: delivery.first_name, order_number: delivery.order_number)
      sent = Ses::SendEmailService.new(client, shared: true).call(
        to: delivery.email, subject: email.subject, html_body: email.html, text_body: email.text,
        tags: { source: 'order_confirmation', delivery_id: delivery.id }
      )
      return postpone(delivery, 'O e-mail não pôde ser enviado agora') unless sent

      sent!(delivery, subject_sent: email.subject, body_sent: email.text)
    rescue Aws::Errors::ServiceError => e
      postpone(delivery, "E-mail: #{e.message}")
    end

    def send_whatsapp(delivery, message)
      client = delivery.client
      template = message.whatsapp_template
      return postpone(delivery, 'API Oficial do WhatsApp não configurada') unless client.whatsapp_ready?
      return postpone(delivery, 'O modelo não está aprovado na Meta') unless template&.order_confirmation_ready?
      return postpone(delivery, 'Limite diário de WhatsApp atingido') if Billing::Usage.new(client).limit_reached?('whatsapp')

      values = [delivery.first_name.presence || 'cliente', delivery.order_number]
      message_id = Whatsapp::Cloud::Api.new(client).send_template(
        to: delivery.phone, name: template.name, language: template.language,
        body_params: values.first(template.body_variables.size),
        url_button_param: (delivery.slug if template.newsletter_button?), url_button_index: template.url_button_index || 0
      )
      body = template.order_confirmation_preview(*values)
      sent!(delivery, provider_message_id: message_id, body_sent: body)
      WhatsappChats::LogOutbound.call(client, phone: delivery.phone, body:, wamid: message_id,
                                              source: 'order_confirmation', label: 'Automação: pedido confirmado')
    rescue Whatsapp::Cloud::Api::RateLimited, Whatsapp::Cloud::Api::Paused, Whatsapp::Cloud::Api::NotConfigured => e
      postpone(delivery, "WhatsApp: #{e.message}")
    rescue Whatsapp::Cloud::Api::Error => e
      # Sem código = a Meta não respondeu: tenta de novo. Bloqueio e demais recusas são definitivos.
      e.code.nil? && !e.is_a?(Whatsapp::Cloud::Api::Blocked) ? postpone(delivery, e.message) : fail!(delivery, e.message)
    end

    def sent!(delivery, attrs)
      delivery.update!(status: 'sent', sent_at: Time.current, error_message: nil, **attrs)
    end

    def fail!(delivery, reason) = delivery.update!(status: 'failed', error_message: reason.to_s.first(250))
    def postpone(delivery, reason) = delivery.update!(error_message: reason.to_s.first(250))
  end
end
