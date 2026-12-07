module Ses
  class EventRecorder
    TYPES = { 'Delivery' => 'delivery', 'Bounce' => 'bounce', 'Complaint' => 'complaint', 'Open' => 'open',
              'Click' => 'click', 'Reject' => 'reject' }.freeze
    SUPPRESSIONS = { 'bounce' => 'bounce', 'complaint' => 'complaint' }.freeze

    def initialize(payload)
      @payload = payload
    end

    def call
      return unless event_type && client && target

      event = EmailEvent.create!(attributes)
      suppress(event)
      update_order_confirmation(event)
      event
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    private

    attr_reader :payload

    def event_type = TYPES[payload['eventType'] || payload['notificationType']]
    def mail = payload['mail'].to_h
    def event_tag(name) = mail.dig('tags', name)&.first
    def client = @client ||= Client.find_by(id: event_tag('client_id'))

    def target
      @target ||= case event_tag('source')
                  when 'campaign' then campaign_target
                  when 'back_in_stock' then alert_target
                  when 'order_confirmation' then order_confirmation_target
                  when 'flow' then flow_target
                  end
    end

    def campaign_target
      campaign = client.campaigns.find_by(id: event_tag('campaign_id'))
      return unless campaign

      { source: 'campaign', campaign:, campaign_recipient: campaign.recipients.find_by(id: event_tag('recipient_id')) }
    end

    def alert_target
      alert = client.back_in_stock_alerts.find_by(id: event_tag('alert_id'))
      { source: 'back_in_stock', back_in_stock_alert: alert } if alert
    end

    def order_confirmation_target
      delivery = client.order_confirmation_deliveries.find_by(id: event_tag('delivery_id'))
      { source: 'order_confirmation', order_confirmation_delivery: delivery } if delivery
    end

    def flow_target
      delivery = FlowDelivery.find_by(id: event_tag('delivery_id'), client_id: client.id)
      { source: 'flow', flow_delivery: delivery } if delivery
    end

    ORDER_CONFIRMATION_STATUS = { 'delivery' => 'delivered', 'open' => 'read', 'click' => 'read',
                                  'bounce' => 'failed', 'reject' => 'failed' }.freeze

    def update_order_confirmation(event)
      status = ORDER_CONFIRMATION_STATUS[event.event_type]
      return unless event.order_confirmation_delivery && status

      event.order_confirmation_delivery.apply_status!(status, at: event.occurred_at,
                                                              error: ('E-mail recusado pelo destinatário' if status == 'failed'))
    end

    def attributes
      target.merge(client:, event_type:, ses_message_id: mail['messageId'], occurred_at: occurred_at,
                   bounce_type: payload.dig('bounce', 'bounceType')&.downcase, link: payload.dig('click', 'link'))
    end

    def occurred_at
      Time.zone.parse(payload.dig(event_type, 'timestamp').to_s) || Time.zone.parse(mail['timestamp'].to_s) || Time.current
    end

    def suppress(event)
      return unless SUPPRESSIONS.key?(event.event_type)
      return if event.event_type == 'bounce' && event.bounce_type != 'permanent'

      address = recipient_address
      EmailSuppression.unsubscribe!(client, address, source: SUPPRESSIONS.fetch(event.event_type)) if address.present?
    rescue ActiveRecord::RecordInvalid
      nil
    end

    def recipient_address
      listed = payload.dig('bounce', 'bouncedRecipients') || payload.dig('complaint', 'complainedRecipients')
      listed&.first&.dig('emailAddress') || mail['destination']&.first
    end
  end
end
