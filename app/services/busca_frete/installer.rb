module BuscaFrete
  module Installer
    module_function

    def ensure!(shop:, id_token:)
      client = Client.find_or_initialize_by(shop_domain: shop)
      return client if client.persisted? && client.access_token.present? && client.status != 'uninstalled'

      token = TokenExchange.call(shop: shop, id_token: id_token)
      client.assign_attributes(token.slice(:access_token, :refresh_token, :access_token_expires_at, :refresh_token_expires_at))
      client.assign_attributes(scopes: token[:scope], installed_at: Time.current, uninstalled_at: nil)
      if client.new_record? || client.status == 'uninstalled'
        client.assign_attributes(status: 'pending_plan', plan_key: nil, quota_limit: 0, quotes_used: 0,
                                 subscription_gid: nil, cycle_started_at: nil, cycle_ends_at: nil)
      end
      client.save!
      AfterInstallJob.perform_later(client.id)
      client
    end
  end
end
