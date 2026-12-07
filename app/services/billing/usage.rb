module Billing
  # Envios de WhatsApp e e-mail de um cliente, e se o limite diário já foi atingido.
  class Usage
    CHANNELS = %w[whatsapp email].freeze

    def initialize(client)
      @client = client
    end

    def count(channel, range)
      return email_scope(range).sum(:count) unless channel == 'whatsapp'

      whatsapp_scope(range).count + campaign_whatsapp_scope(range).count + order_confirmation_whatsapp_scope(range).count +
        flow_whatsapp_scope(range).count
    end

    # Mensagens de campanha pela API Oficial aceitas pela Meta (base da taxa da plataforma).
    def campaign_whatsapp_count(range) = campaign_whatsapp_scope(range).count

    # Mensagens da recuperação de carrinho pela API Oficial aceitas pela Meta (também pagam a taxa).
    def cart_recovery_whatsapp_count(range) = whatsapp_scope(range).count

    # Mensagens de pedido confirmado pela API Oficial aceitas pela Meta (também pagam a taxa).
    def order_confirmation_whatsapp_count(range) = order_confirmation_whatsapp_scope(range).count

    def today(channel)
      count(channel, today_range(channel))
    end

    def daily_limit(channel)
      limit = channel == 'whatsapp' ? client.daily_whatsapp_limit : client.daily_email_limit
      limit if limit.to_i.positive?
    end

    def limit_reached?(channel)
      limit = daily_limit(channel)
      limit.present? && today(channel) >= limit
    end

    # { Date => quantidade } dos últimos `days` dias, incluindo hoje e dias zerados.
    def daily_series(channel, days: 14)
      first = Time.zone.today - (days - 1)
      counts =
        if channel == 'whatsapp'
          whatsapp_scope(first.beginning_of_day..).group(day_sql('abandoned_checkouts.first_notified_at')).count
                                                   .transform_keys(&:to_date)
                                                   .merge(campaign_whatsapp_scope(first.beginning_of_day..)
                                                     .group(day_sql('campaign_recipients.sent_at')).count
                                                     .transform_keys(&:to_date)) { |_day, a, b| a + b }
                                                   .merge(order_confirmation_whatsapp_scope(first.beginning_of_day..)
                                                     .group(day_sql('order_confirmation_deliveries.sent_at')).count
                                                     .transform_keys(&:to_date)) { |_day, a, b| a + b }
                                                   .merge(flow_whatsapp_scope(first.beginning_of_day..)
                                                     .group(day_sql('flow_deliveries.sent_at')).count
                                                     .transform_keys(&:to_date)) { |_day, a, b| a + b }
        else
          email_scope(first..).group(:day).sum(:count)
        end
      (first..Time.zone.today).index_with { |day| counts.fetch(day, 0) }
    end

    private

    attr_reader :client

    def today_range(channel)
      today = Time.zone.today
      channel == 'whatsapp' ? today.all_day : today..today
    end

    # Recuperação de carrinho enviada pela API Oficial e aceita pela Meta (sem motivo de falha).
    def whatsapp_scope(range)
      client.abandoned_checkouts.where(whatsapp_provider: 'cloud', skip_reason: nil, first_notified_at: range)
    end

    # Mensagens de campanha enviadas pela API Oficial (Cloud API) e aceitas pela Meta.
    def campaign_whatsapp_scope(range)
      CampaignRecipient.joins(:campaign).where(campaigns: { client_id: client.id })
                       .where(channel: 'whatsapp', status: 'sent', sent_at: range)
    end

    def order_confirmation_whatsapp_scope(range)
      client.order_confirmation_deliveries.where(channel: 'whatsapp', sent_at: range)
    end

    # Mensagens dos funis pela API Oficial aceitas pela Meta.
    def flow_whatsapp_scope(range)
      FlowDelivery.where(client_id: client.id, channel: 'whatsapp', status: 'sent', sent_at: range)
    end

    def email_scope(range)
      MessageUsage.where(client:, channel: 'email', day: range)
    end

    def day_sql(column)
      Arel.sql(ActiveRecord::Base.sanitize_sql_array(["DATE(#{column} AT TIME ZONE 'UTC' AT TIME ZONE ?)", Time.zone.tzinfo.name]))
    end
  end
end
