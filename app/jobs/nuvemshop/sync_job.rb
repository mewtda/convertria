module Nuvemshop
  # Sincronização de uma loja. Sem webhook_url/full é só o que mudou desde a última vez;
  # na conexão (full: true) traz o histórico inteiro e cadastra os webhooks.
  class SyncJob < ApplicationJob
    queue_as :default

    # Margem para não perder o que mudou enquanto a sincronização anterior rodava.
    OVERLAP = 15.minutes

    def perform(client_id, full: false, webhook_url: nil)
      client = Client.find_by(id: client_id)
      return unless client&.nuvemshop_configured?

      sync = Sync.new(client)
      sync.register_webhooks(webhook_url) if webhook_url.present?

      since = full || client.nuvemshop_synced_at.nil? ? nil : client.nuvemshop_synced_at - OVERLAP
      result = sync.run(updated_since: since)
      Rails.logger.info "[Nuvemshop::SyncJob] #{client.name}: #{result.inspect}"
    rescue Api::Error => e
      raise unless e.status == 401

      # Token recusado: a loja desinstalou o app. Fica desconectado até instalar de novo.
      client.update!(nuvemshop_access_token: nil)
      Rails.logger.warn "[Nuvemshop::SyncJob] #{client.name}: token recusado, loja desconectada"
    end
  end
end
