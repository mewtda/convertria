module BuscaFrete
  class UsageAlertJob < ApplicationJob
    queue_as :default

    def perform(client_id)
      client = Client.find(client_id)
      pct = client.usage_percent

      level = if pct >= 100 && client.alert_100_sent_at.nil?
                client.update!(alert_100_sent_at: Time.current, alert_80_sent_at: client.alert_80_sent_at || Time.current)
                100
              elsif pct >= 80 && client.alert_80_sent_at.nil?
                client.update!(alert_80_sent_at: Time.current)
                80
              end
      return if level.nil? || !BuscaFrete.mail_enabled? || client.shop_email.blank?

      UsageMailer.quota_alert(client, level).deliver_now
    rescue StandardError => e
      Rails.logger.error("[BuscaFrete] alerta de cota falhou: #{e.class}: #{e.message}")
    end
  end
end
