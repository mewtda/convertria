module Flows
  module Senders
    # E-mail de um passo do funil pelo SES, com {nome}, {loja} e, no gatilho de checkout, {link_carrinho}
    # (também o destino dos botões sem link próprio).
    class Email < Base
      RETRY_THROTTLE = 1.minute

      def channel = 'email'

      private

      def perform
        template = client.email_templates.find_by(id: step['email_template_id'])
        return record(:failed, error: 'O modelo de e-mail foi excluído') unless template
        return record(:skipped, error: 'Sem e-mail') if address.blank?
        return record(:blocked, error: 'Na lista de recusa de e-mail') if EmailSuppression.suppressed?(client, address)
        return [:retry, 1.hour.from_now] unless client.ses_domain_verified?
        return [:retry, 1.hour.from_now] if Ses::Reputation.new(client).pause_reason
        return [:retry, next_morning] if Billing::Usage.new(client).limit_reached?('email')

        send_mail(template)
      rescue Aws::SESV2::Errors::TooManyRequestsException
        [:retry, RETRY_THROTTLE.from_now]
      rescue Aws::Errors::ServiceError => e
        record(:failed, error: e.message.to_s.first(250))
      end

      # A entrega nasce antes do envio para o id ir na tag do SES (aberturas e cliques voltam ligados a ela).
      def send_mail(template)
        delivery = run.deliveries.create!(flow:, client:, step_id:, channel:, status: 'failed', email: address,
                                          error: 'Enviando')
        mail = message_for(template)
        sent = Ses::SendEmailService.new(client).call(
          to: address, subject: mail.subject, html_body: mail.html, text_body: mail.text,
          unsubscribe_url: mail.unsubscribe_url, marketing: true,
          tags: { source: 'flow', delivery_id: delivery.id, flow_id: flow.id }
        )
        if sent
          delivery.update!(status: 'sent', sent_at: Time.current, error: nil)
          :sent
        else
          delivery.update!(error: 'O envio não foi aceito')
          :failed
        end
      rescue ActiveRecord::RecordNotUnique
        :sent
      rescue StandardError
        delivery&.destroy
        raise
      end

      def address = run.email.to_s.strip.downcase.presence

      def message_for(template)
        variables = { nome: run.first_name, loja: client.name }
        variables[:link_carrinho] = cart_link if cart_link
        EmailTemplates::Message.new(
          template, variables:, default_url: cart_link || default_url, logo_url:,
                    unsubscribe_url: EmailSuppression.unsubscribe_url(client, address, template:)
        )
      end

      def default_url
        client.storefront_url.then { |url| url.to_s.match?(%r{\Ahttps?://[^/]+\z}) ? url : BackInStockSetting::WIDGET_HOST }
      end

      def logo_url
        return unless client.logo.attached?

        Rails.application.routes.url_helpers.rails_blob_url(client.logo, host: BackInStockSetting::WIDGET_HOST)
      end
    end
  end
end
