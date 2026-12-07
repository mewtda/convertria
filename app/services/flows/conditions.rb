module Flows
  # Avalia as condições das divisões (e a saída por compra) para uma pessoa no funil.
  class Conditions
    def initialize(run)
      @run = run
      @client = run.client
    end

    def met?(condition)
      condition = condition.to_h.stringify_keys
      case condition['kind']
      when 'purchased_since_entry' then purchased_since_entry?
      when 'opened_email' then email_event?('open')
      when 'clicked_email' then email_event?('click')
      when 'in_segment' then in_segment?(condition['segment_id'])
      when 'cart_total_gte' then checkout.present? && checkout.total_price.to_d >= decimal(condition['value'])
      when 'cart_has_product' then cart_has_product?(condition['value'])
      else false
      end
    end

    # Comprou (pedido não cancelado) depois de entrar no funil, ou recuperou o carrinho que o trouxe.
    def purchased_since_entry?
      return true if checkout&.completed_at.present?

      ids = customer_ids
      ids.any? && Order.where(client_id: client.id, customer_id: ids, cancelled_at: nil)
                 .where(shopify_creation_date: run.entered_at..).exists?
    end

    private

    attr_reader :run, :client

    def checkout = run.abandoned_checkout

    def customer_ids
      ids = Array(run.customer_profile&.customer_ids) + [checkout&.customer_id]
      email = run.email.to_s.strip.downcase.presence
      ids += Customer.where(client_id: client.id).where('LOWER(email) = ?', email).pluck(:id) if email
      ids.compact.uniq
    end

    def email_event?(type)
      EmailEvent.where(flow_delivery_id: run.deliveries.select(:id), event_type: type).exists?
    end

    def in_segment?(segment_id)
      segment = client.segments.find_by(id: segment_id)
      return false unless segment && run.customer_profile_id

      segment.profiles.where(id: run.customer_profile_id).exists?
    end

    def cart_has_product?(value)
      term = value.to_s.strip.downcase
      return false if term.blank? || checkout.nil?

      Array(checkout.line_items).any? { |item| item.to_h.stringify_keys['title'].to_s.downcase.include?(term) }
    end

    def decimal(value) = value.to_s.tr(',', '.').to_d
  end
end
