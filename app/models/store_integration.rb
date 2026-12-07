# As integrações de uma loja, mostradas como cards no menu Integrações (como no Tiny). Cada uma tem a
# sua tela, com só os campos dela: `fields` qualquer usuário da loja pode salvar; `admin_fields` só a
# equipe Mewtda (os mesmos limites que o cadastro do cliente e as Configurações já tinham).
class StoreIntegration
  SECRET_FIELDS = %i[shopify_access_token shopify_api_secret shopify_storefront_token
                     whatsapp_cloud_access_token meta_access_token].freeze

  attr_reader :key, :name, :category, :description, :logo, :icon, :fields, :admin_fields

  def initialize(key:, name:, category:, description:, status:, logo: nil, icon: nil, fields: [], admin_fields: [],
                 admin_only: false)
    @key = key
    @name = name
    @category = category
    @description = description
    @status = status
    @logo = logo
    @icon = icon
    @fields = fields
    @admin_fields = admin_fields
    @admin_only = admin_only
  end

  ALL = [
    new(key: 'shopify', name: 'Shopify', category: 'Plataformas de loja', logo: 'logos/shopify.svg',
        description: 'Pedidos, clientes, produtos e carrinhos abandonados da loja.',
        fields: %i[shopify_shop_url shopify_access_token shopify_storefront_token],
        admin_fields: %i[site_url cart_link_domain shopify_api_key shopify_api_secret],
        status: ->(c) { c.shopify_shop_url.present? && c.shopify_access_token.present? }),
    new(key: 'nuvemshop', name: 'Nuvemshop', category: 'Plataformas de loja', logo: 'logos/nuvemshop.svg',
        description: 'Pedidos, clientes e produtos pelo app da Nuvemshop.',
        admin_fields: %i[nuvemshop_store_url],
        status: ->(c) { c.nuvemshop_configured? }),
    new(key: 'whatsapp', name: 'WhatsApp', category: 'Mensagens', logo: 'logos/whatsapp.svg',
        description: 'API Oficial do WhatsApp: notificações, campanhas e chat.',
        fields: %i[whatsapp_cloud_phone_number_id whatsapp_cloud_business_account_id whatsapp_cloud_access_token],
        status: ->(c) { c.whatsapp_ready? }),
    new(key: 'meta', name: 'Meta Ads', category: 'Anúncios', logo: 'logos/meta.svg',
        description: 'Investimento do Facebook e Instagram para ROAS e CAC.',
        fields: %i[meta_ad_account_id meta_access_token],
        status: ->(c) { c.meta_access_token.present? && c.meta_ad_account_id.present? }),
    new(key: 'google', name: 'Google Ads', category: 'Anúncios', logo: 'logos/googleads.svg',
        description: 'Investimento do Google Ads ao lado do faturamento.',
        fields: %i[google_ads_customer_id],
        status: ->(c) { c.google_ads_connected_at.present? }),
    new(key: 'tiny', name: 'Tiny ERP', category: 'ERP', icon: 'fa-boxes-stacked',
        description: 'Contas do Tiny por CNPJ: notas, estoque e transferências.',
        admin_only: true,
        status: ->(c) { c.tiny_accounts.any?(&:connected?) })
  ].freeze

  def self.available_for(user) = ALL.reject { |integration| integration.admin_only? && !user.admin? }

  def self.find_for(user, key) = available_for(user).find { |integration| integration.key == key.to_s }

  def admin_only? = @admin_only

  def configured?(client) = @status.call(client) ? true : false

  def permitted_fields(user) = user.admin? ? fields + admin_fields : fields

  # Tiny tem formulários próprios (uma conta por CNPJ); as outras salvam campos do cliente.
  def client_form? = (fields + admin_fields).any?

  def to_param = key
end
