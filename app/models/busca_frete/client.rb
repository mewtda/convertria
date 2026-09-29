module BuscaFrete
  class Client < ApplicationRecord
    STATUSES = %w[pending_plan active quota_exceeded frozen uninstalled].freeze
    SHOP_DOMAIN_FORMAT = /\A[a-z0-9][a-z0-9-]*\.myshopify\.com\z/

    has_one :setting, dependent: :destroy
    has_many :provider_credentials, dependent: :destroy
    has_many :quote_attempts, dependent: :delete_all
    has_many :custom_plans, dependent: :destroy

    encrypts :access_token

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

    def credential_for(provider)
      provider_credentials.find_or_initialize_by(provider: provider.to_s)
    end
  end
end
