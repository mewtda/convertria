module Nuvemshop
  # Sincronização de uma loja. Sem webhook_url/full é só o que mudou desde a última vez;
  # na conexão (full: true) traz o histórico inteiro e cadastra os webhooks.
  #
  # Roda na fila "sync" (capsule própria no config/initializers/sidekiq.rb): várias lojas ao mesmo
  # tempo, sem segurar a fila default (campanhas, WhatsApp). A mesma loja não roda duas vezes junto.
  class SyncJob < ApplicationJob
    queue_as :sync

    LOCK_CLASS = 7_281 # primeira metade da chave da trava (pg_try_advisory_lock); a segunda é o id da loja

    # Margem para não perder o que mudou enquanto a sincronização anterior rodava.
    OVERLAP = 15.minutes

    def perform(client_id, full: false, webhook_url: nil)
      ran = with_store_lock(client_id) { sync(client_id, full:, webhook_url:) }
      return if ran || !(full || webhook_url)

      # A primeira sincronização (conexão) não pode ser perdida: tenta de novo daqui a pouco.
      self.class.set(wait: 2.minutes).perform_later(client_id, full:, webhook_url:)
    end

    private

    def sync(client_id, full:, webhook_url:)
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

    # Se a mesma loja já está sincronizando (ex.: a conexão e a rodada da hora), esta rodada é pulada (false).
    def with_store_lock(client_id)
      connection = ActiveRecord::Base.connection
      # Sem o cache de consultas: senão a segunda tentativa recebe o resultado da primeira.
      locked = connection.uncached { connection.select_value("SELECT pg_try_advisory_lock(#{LOCK_CLASS}, #{client_id.to_i})") }
      unless locked
        Rails.logger.info("[Nuvemshop::SyncJob] loja #{client_id} já está sincronizando; pulando")
        return false
      end

      begin
        yield
        true
      ensure
        connection.uncached { connection.select_value("SELECT pg_advisory_unlock(#{LOCK_CLASS}, #{client_id.to_i})") }
      end
    end
  end
end
