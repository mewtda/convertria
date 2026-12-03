module Tiny
  # Renova de hora em hora as conexões da API v3. Falha passageira é tentada na próxima hora; recusa pede reconexão.
  class RefreshTokensJob < ApplicationJob
    queue_as :default

    def perform
      TinyAccount.connected.find_each do |account|
        Oauth.new(account).refresh!
      rescue Oauth::Rejected => e
        account.update_columns(connection_error: "#{e.message}. Reconecte a conta.", updated_at: Time.current)
      rescue Oauth::Error => e
        Rails.logger.warn "[Tiny::RefreshTokens] conta #{account.id}: #{e.message}"
      end
    end
  end
end
