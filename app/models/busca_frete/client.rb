module BuscaFrete
  class Client < ApplicationRecord
    STATUSES = %w[pending_plan active quota_exceeded frozen uninstalled].freeze
    SHOP_DOMAIN_FORMAT = /\A[a-z0-9][a-z0-9-]*\.myshopify\.com\z/

    has_one :setting, dependent: :destroy
    has_many :provider_credentials, dependent: :destroy
    has_many :quote_attempts, dependent: :delete_all
    has_many :custom_plans, dependent: :destroy

    encrypts :access_token, :refresh_token

    REFRESH_MARGIN = 5.minutes

    validates :shop_domain, presence: true, uniqueness: true, format: { with: SHOP_DOMAIN_FORMAT }
    validates :status, inclusion: { in: STATUSES }

    after_create :create_setting!

    def serving? = status == 'active'
    def store_handle = shop_domain.delete_suffix('.myshopify.com')
    def admin_app_url = "https://admin.shopify.com/store/#{store_handle}/apps/#{BuscaFrete.app_handle}"

    def usage_percent
      return 0.0 if quota_limit.to_i.zero?

      ((quotes_used * 100.0) / quota_limit).round(1)
    end

    # Access token válido para a Admin API, renovando pelo refresh token quando está
    # perto de expirar. Lock na linha: o refresh token é rotativo e só vale uma vez.
    def fresh_access_token!(force: false)
      return access_token unless force || token_expiring?

      with_lock do
        return access_token unless force || token_expiring?

        if refresh_token.blank? || refresh_token_expires_at&.past?
          raise TokenExchange::Error, 'sem refresh token válido'
        end

        token = TokenExchange.refresh(shop: shop_domain, refresh_token: refresh_token)
        update!(token.slice(:access_token, :refresh_token, :access_token_expires_at, :refresh_token_expires_at))
      end
      access_token
    rescue TokenExchange::Error
      # Sem token: o próximo acesso ao admin embutido faz o token exchange de novo.
      update!(access_token: nil, refresh_token: nil, access_token_expires_at: nil)
      raise
    end

    def token_expiring?
      access_token_expires_at.present? && access_token_expires_at < REFRESH_MARGIN.from_now
    end

    def credential_for(provider)
      provider_credentials.find_or_initialize_by(provider: provider.to_s)
    end
  end
end
