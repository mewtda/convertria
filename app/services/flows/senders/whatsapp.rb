module Flows
  module Senders
    # WhatsApp de um passo do funil pela API Oficial (modelo aprovado). {{1}} = primeiro nome; o botão de link
    # recebe o slug do checkout (/carrinho/:slug); o "Copiar código" recebe o cupom do passo. Só entre 8h e 21h.
    class Whatsapp < Base
      SEND_HOURS = (8...21)
      RATE_LIMIT_WAIT = 1.minute

      def channel = 'whatsapp'

      private

      def perform
        template = client.whatsapp_templates.find_by(id: step['whatsapp_template_id'])
        return record(:failed, error: 'O modelo de WhatsApp foi excluído') unless template
        return record(:skipped, error: 'Sem celular válido') if phone.blank?
        return [:retry, 1.hour.from_now] unless template.approved?
        if needs_cart_link?(template) && checkout.nil?
          return record(:failed, error: 'O modelo usa o link do carrinho, que só existe no gatilho de checkout')
        end

        wait = quiet_hours_wait
        return [:retry, wait] if wait
        return [:retry, next_morning] if Billing::Usage.new(client).limit_reached?('whatsapp')

        send_template(template)
      end

      def send_template(template)
        coupon = step['coupon_code'].presence
        checkout.update!(first_coupon_code: coupon) if coupon && checkout && checkout.first_coupon_code.blank?
        params = template.uses_variable? ? [run.first_name] : []
        id = api.send_template(
          to: phone, name: template.name, language: template.language, body_params: params,
          url_button_param: (checkout.slug if needs_cart_link?(template)), url_button_index: template.url_button_index || 0,
          copy_code: (coupon if template.copy_code_button_index), copy_code_index: template.copy_code_button_index
        )
        ::WhatsappChats::LogOutbound.call(client, phone:, body: template.preview_body(params.first || 'cliente'),
                                                  wamid: id, source: 'flow', label: "Funil: #{flow.name}")
        record(:sent, phone:, provider_message_id: id)
      rescue ::Whatsapp::Cloud::Api::RateLimited
        [:retry, RATE_LIMIT_WAIT.from_now]
      rescue ::Whatsapp::Cloud::Api::Paused => e
        template.update_columns(status: 'paused', updated_at: Time.current) if e.template_problem?
        [:retry, 1.hour.from_now]
      rescue ::Whatsapp::Cloud::Api::NotConfigured
        [:retry, 1.hour.from_now]
      rescue ::Whatsapp::Cloud::Api::Blocked => e
        record(:blocked, phone:, error: e.message.to_s.first(250))
      rescue ::Whatsapp::Cloud::Api::Error => e
        return [:retry, RATE_LIMIT_WAIT.from_now] if e.code.nil?

        record(:failed, phone:, error: e.message.to_s.first(250))
      end

      def phone = @phone ||= ::Whatsapp::Phone.normalize(run.phone)
      def api = @api ||= ::Whatsapp::Cloud::Api.new(client)
      def needs_cart_link?(template) = template.button_url.to_s.include?(WhatsappTemplate::VARIABLE) && !template.newsletter_button?

      def quiet_hours_wait
        now = Time.current.in_time_zone
        return if SEND_HOURS.cover?(now.hour)

        now.hour < SEND_HOURS.first ? now.change(hour: SEND_HOURS.first) : next_morning(now)
      end
    end
  end
end
