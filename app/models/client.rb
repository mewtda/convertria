class Client < ApplicationRecord
  # Roda antes dos `dependent:` abaixo: os pedidos apontam para landing pages e os eventos de e-mail para
  # campanhas, então os dados da loja saem primeiro.
  before_destroy :purge_store_data, prepend: true

  has_many :users, dependent: :nullify
  has_many :automations, dependent: :destroy
  has_many :order_confirmation_deliveries, dependent: :delete_all
  has_many :ad_costs, dependent: :destroy
  has_many :refunds, dependent: :destroy
  has_many :goals, dependent: :destroy
  has_many :abandoned_checkouts, dependent: :destroy
  has_many :whatsapp_chats, dependent: :destroy
  has_many :size_charts, dependent: :destroy
  has_many :size_chart_events, dependent: :delete_all
  has_one :size_chart_setting, dependent: :destroy
  has_one :shipping_setting, dependent: :destroy
  has_many :shipping_quotes, dependent: :delete_all
  has_many :customer_wishlists, dependent: :delete_all
  has_many :wishlist_events, dependent: :delete_all
  has_many :whatsapp_quick_replies, dependent: :delete_all
  has_one :popup, dependent: :destroy
  has_one :back_in_stock_setting, dependent: :destroy
  has_many :back_in_stock_alerts, dependent: :destroy
  has_many :email_templates, dependent: :destroy
  has_many :whatsapp_templates, dependent: :destroy
  has_many :email_suppressions, dependent: :destroy
  has_many :campaigns, dependent: :destroy
  has_many :flows, dependent: :destroy
  has_many :message_usages, dependent: :delete_all
  has_many :customer_profiles, dependent: :delete_all
  has_many :customers, dependent: :nullify
  has_many :segments, dependent: :destroy
  has_many :landing_pages, dependent: :destroy
  has_many :billing_charges, dependent: :destroy
  has_many :conversion_insights, dependent: :destroy
  has_many :tiny_accounts, dependent: :destroy
  has_many :tiny_transfers, dependent: :delete_all
  has_many :tiny_entry_notes, dependent: :delete_all
  has_many :tiny_branch_orders, dependent: :delete_all
  has_many :tiny_store_orders, dependent: :delete_all
  has_many :shopify_proxy_calls, dependent: :delete_all
  has_many :custom_automation_settings, dependent: :delete_all
  has_many :pre_sale_variants, dependent: :destroy
  has_many :pre_sale_order_items, dependent: :delete_all
  has_one_attached :logo

  validates :plan_price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :daily_whatsapp_limit, :daily_email_limit,
            numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  # Contato de cobrança: para onde o Asaas manda a Fatura (às vezes é o financeiro, não o dono da loja).
  # Obrigatório para quem é cobrado (tem CPF/CNPJ); só é checado quando os dados de cobrança mudam, para
  # não travar outras edições de clientes antigos.
  validates :billing_email, :billing_phone, presence: true,
                                            if: -> { billing_document.present? && billing_contact_changing? }
  validates :billing_email, format: { with: URI::MailTo::EMAIL_REGEXP, message: 'não parece um e-mail válido' },
                            allow_blank: true
  validate :billing_phone_must_be_valid, if: -> { billing_phone.present? }

  # Celular de cobrança só com DDD + número (o Asaas não aceita o +55).
  def billing_phone_digits
    digits = billing_phone.to_s.gsub(/\D/, '')
    digits = digits.delete_prefix('55') if digits.length > 11
    digits.presence
  end

  # Aceita preço no formato brasileiro ("1.299,90") vindo do formulário do admin.
  def plan_price=(value)
    value = value.delete('.').tr(',', '.') if value.is_a?(String) && value.include?(',')
    super
  end

  LOGO_CONTENT_TYPES = %w[image/png image/jpeg image/avif].freeze
  LOGO_MAX_SIZE = 2.megabytes

  encrypts :meta_access_token, :google_ads_refresh_token, :shopify_api_secret, :shopify_storefront_token,
           :whatsapp_cloud_access_token, :nuvemshop_access_token, :shopify_refresh_token, :wishlist_secret

  # Token colado à mão no admin (app customizado da loja) não tem refresh: apaga o par do token que expira.
  before_save :clear_shopify_refresh_token, if: -> { will_save_change_to_shopify_access_token? && !will_save_change_to_shopify_refresh_token? }

  before_validation :generate_slug, if: -> { slug.blank? && name.present? }
  # Domínio de links da recuperação de carrinho (ex.: link.fernandafarah.com.br): um CNAME da loja para o
  # painel, para o botão do WhatsApp mostrar o domínio da loja. Guardado só como host, sem https:// nem barra.
  # Cliente sem Shopify (ex.: Nuvemshop) chega do formulário com a URL em branco: guarda nil, porque o
  # índice único deixa vários NULL mas só um "".
  normalizes :shopify_shop_url, with: ->(value) { value.to_s.strip.presence }
  # Loja Nuvemshop guardada só como host (ex.: shopaylla2.lojavirtualnuvem.com.br), sem https:// nem /admin.
  normalizes :nuvemshop_store_url, with: ->(value) { value.to_s.strip.downcase.sub(%r{\Ahttps?://}, '').split('/').first.presence }
  normalizes :cart_link_domain, with: ->(value) { value.to_s.strip.downcase.sub(%r{\Ahttps?://}, '').split('/').first.presence }

  validates :name, presence: true
  validates :email, presence: true
  validates :site_url, format: { with: %r{\Ahttps?://}, message: 'deve começar com http:// ou https://' },
                       allow_blank: true
  validates :email_sending_domain,
            format: { with: /\A([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}\z/i,
                      message: 'não parece um domínio válido' },
            allow_blank: true
  normalizes :email_reply_to, with: ->(value) { value.to_s.strip.downcase.presence }
  validates :email_reply_to, format: { with: URI::MailTo::EMAIL_REGEXP, message: 'não parece um e-mail válido' }, allow_blank: true
  validates :cart_link_domain,
            format: { with: /\A([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}\z/,
                      message: 'não parece um domínio válido' },
            uniqueness: true, allow_blank: true
  validate :logo_must_be_png_or_jpeg, if: -> { logo.attached? }
  validate :logo_must_be_small, if: -> { logo.attached? }
  validates :slug, presence: true, uniqueness: true,
                   format: { with: LandingPage::SLUG_FORMAT, message: 'use só letras minúsculas, números e hífens' },
                   exclusion: { in: LandingPage::RESERVED_PREFIXES, message: 'é reservado pelo sistema' }

  # Link do botão "Finalizar compra" para colar no modelo da Meta: no domínio da loja quando ele está configurado.
  def cart_link_base
    "https://#{cart_link_domain.presence || 'www.mewtda.com.br'}/carrinho/"
  end

  def site_url_configured?
    site_url.present?
  end

  # API Oficial do WhatsApp (Cloud API da Meta): o único canal de WhatsApp do painel.
  def whatsapp_cloud_configured?
    whatsapp_cloud_phone_number_id.present? && whatsapp_cloud_access_token.present?
  end

  # Pronto para enviar pela API Oficial: número, conta (WABA) e token preenchidos.
  def whatsapp_ready?
    whatsapp_cloud_configured? && whatsapp_cloud_business_account_id.present?
  end

  def shopify_configured?
    shopify_shop_url.present? && read_attribute(:shopify_access_token).present?
  end

  # Token da Admin API. Se for um token que expira (apps novos), renova antes de vencer
  # (Shopify::AccessToken). Falhando a renovação, devolve o atual: a chamada à Shopify é que vai reclamar.
  def shopify_access_token
    token = super
    return token if shopify_refresh_token.blank? || Shopify::AccessToken.fresh?(self)

    Shopify::AccessToken.refresh!(self)
    super
  rescue Shopify::AccessToken::Error, HTTParty::Error, SocketError, SystemCallError, Timeout::Error => e
    Rails.logger.error("[Shopify::AccessToken] Falha ao renovar o token do cliente #{id}: #{e.message}")
    token
  end

  # Plataforma da loja, para o ícone ao lado do nome (seletor de cliente, breadcrumb, lista).
  def platform
    if nuvemshop_store_url.present? || nuvemshop_store_id.present? then :nuvemshop
    elsif shopify_shop_url.present? then :shopify
    end
  end

  def nuvemshop_configured?
    nuvemshop_store_id.present? && nuvemshop_access_token.present?
  end

  def shopify_admin_handle
    shopify_shop_url.to_s.sub(%r{\Ahttps?://}, '').split('.').first
  end

  def storefront_configured?
    shopify_shop_url.present? && shopify_storefront_token.present?
  end

  # Módulos do app próprio da loja no admin da Shopify (Shopify::AppController). Cada cliente liga os seus.
  SHOPIFY_APP_MODULES = { 'pre_venda' => 'Pré-venda', 'de_volta_ao_estoque' => 'De volta ao estoque',
                          'notas_entrada' => 'Notas de Entrada',
                          'mushrooms' => 'Mushrooms', 'tabela_medidas' => 'Tabela de medidas',
                          'favoritos' => 'Favoritos', 'imagens_variacao' => 'Imagens por variação',
                          'variantes_colecao' => 'Variantes na coleção', 'frete' => 'Frete' }.freeze

  def shopify_app_module?(key) = shopify_app_modules.include?(key.to_s)

  # Favoritos na loja: o tema assina o id da cliente logada com esta chave ({{ customer.id | hmac_sha256: '...' }}).
  def valid_wishlist_signature?(customer_id, signature)
    wishlist_secret.present? && signature.present? &&
      ActiveSupport::SecurityUtils.secure_compare(OpenSSL::HMAC.hexdigest('SHA256', wishlist_secret, customer_id.to_s), signature.to_s)
  end

  # Só os endereços da própria loja: o site, o domínio Shopify e os outros domínios ligados a ela na Shopify.
  def storefront_origin?(origin)
    return false if origin.blank?

    asked = host_of(origin)
    return false if asked.blank?

    storefront_hosts(remote: false).include?(asked) || shopify_domains.include?(asked)
  end

  # remote: também os outros domínios ligados à loja na Shopify (consulta guardada por 1 hora).
  def storefront_hosts(remote: true)
    hosts = [site_url, shopify_shop_url].compact_blank.map { |url| host_of(url) }
    hosts += shopify_domains if remote
    hosts.compact_blank.uniq
  end

  # Endereço em que a vitrine da Shopify abre hoje (domínio principal). O site_url pode ainda apontar para a
  # plataforma antiga durante uma migração, e lá o link do produto não existe.
  def shopify_primary_url
    return storefront_url unless shopify_configured?

    host = Rails.cache.fetch(['shopify_primary_domain', id, shopify_shop_url], expires_in: 1.hour, skip_nil: true) do
      Shopify::Client.new(self).query('{ shop { primaryDomain { host } } }').dig('shop', 'primaryDomain', 'host').presence
    rescue StandardError => e
      Rails.logger.warn("[Client] Domínio principal da Shopify do cliente #{id}: #{e.message}")
      nil
    end
    host ? "https://#{host}" : storefront_url
  end

  # Falha ao consultar não fica guardada: a próxima visita tenta de novo.
  def shopify_domains
    return [] unless shopify_configured?

    Rails.cache.fetch(['shopify_domains', id, shopify_shop_url], expires_in: 1.hour, skip_nil: true) do
      Shopify::Client.new(self).query('{ shop { domains { host } } }').dig('shop', 'domains')&.map { |d| d['host'].delete_prefix('www.') }
    rescue StandardError => e
      Rails.logger.warn("[Client] Domínios da Shopify do cliente #{id}: #{e.message}")
      nil
    end || []
  end

  # Textos da pré-venda (editáveis no app da loja). {dias} vira "8 dias"/"1 dia"; {data} vira a data de envio.
  PRE_SALE_TEXT_DEFAULTS = {
    'mensagem' => 'Pré Venda: Envio em {dias}',
    'mensagem_hoje' => 'Pré Venda: Envio hoje',
    'propriedade' => 'Envio em {data}'
  }.freeze

  def pre_sale_texts = PRE_SALE_TEXT_DEFAULTS.merge(pre_sale_settings.to_h.slice(*PRE_SALE_TEXT_DEFAULTS.keys).compact_blank)

  def shopify_app_configured?
    shopify_api_key.present? && shopify_api_secret.present?
  end

  def meta_configured?
    meta_access_token.present? && meta_ad_account_id.present?
  end

  def google_ads_configured?
    google_ads_refresh_token.present? && google_ads_customer_id.present?
  end

  def ses_domain_verified?
    ses_verification_status == 'verified'
  end

  def tools_email_domain
    ses_domain_verified? ? email_sending_domain : ENV['SHARED_EMAIL_DOMAIN'].presence
  end

  def storefront_url
    (site_url.presence || shopify_shop_url).to_s.sub(%r{\A(?!https?://)}, 'https://').delete_suffix('/')
  end

  def clear_email_sending!
    update!(email_sending_domain: nil, ses_dkim_tokens: [], ses_verification_status: 'unverified', ses_verified_at: nil)
  end

  # Registros CNAME do Easy DKIM da SES — cada token vira um registro que o
  # cliente precisa cadastrar no DNS do domínio pra provar a propriedade e
  # habilitar o DKIM (formato padrão da AWS quando a identidade é criada sem
  # configuração de assinatura customizada).
  def ses_dns_records
    return [] if email_sending_domain.blank? || ses_dkim_tokens.blank?

    ses_dkim_tokens.map do |token|
      {
        name: "#{token}._domainkey.#{email_sending_domain}",
        type: 'CNAME',
        value: "#{token}.dkim.amazonses.com"
      }
    end
  end

  def mail_from_domain = "#{Ses::DomainIdentityService::MAIL_FROM_PREFIX}.#{email_sending_domain}"

  # Registros que alinham o SPF ao domínio da loja e, com dmarc: true, a sugestão de DMARC para quem não tem.
  def email_alignment_records(dmarc: false)
    return [] if email_sending_domain.blank?

    region = ENV.fetch('AWS_SES_REGION', 'us-east-1')
    records = [{ name: mail_from_domain, type: 'MX', value: "10 feedback-smtp.#{region}.amazonses.com" },
               { name: mail_from_domain, type: 'TXT', value: 'v=spf1 include:amazonses.com ~all' }]
    records << { name: "_dmarc.#{email_sending_domain}", type: 'TXT', value: suggested_dmarc } if dmarc
    records
  end

  private

  def host_of(url)
    URI.parse(url.match?(%r{\Ahttps?://}) ? url : "https://#{url}").host.to_s.delete_prefix('www.')
  rescue URI::InvalidURIError
    ''
  end

  # Relatórios só para um endereço do próprio domínio: em outro, o DMARC exige autorização no DNS de lá.
  def suggested_dmarc
    report = [email_reply_to, email].compact.find { |address| address.downcase.end_with?("@#{email_sending_domain.downcase}") }
    ['v=DMARC1; p=none', ("rua=mailto:#{report}" if report)].compact.join('; ')
  end

  # Dados da loja sem associação com `dependent:` (volumosos, apagados direto no banco), na ordem das
  # chaves estrangeiras.
  def purge_store_data
    purge_order_references
    [EmailEvent, Order, Product, Location, ShopifyEvent, IntegrationUser, CustomAutomationRun,
     AdCostSnapshot].each { |model| model.where(client_id: id).delete_all }
  end

  def purge_order_references
    orders = Order.where(client_id: id).select(:id)
    AutomationAction.where(order_id: orders).delete_all
    Refund.where(order_id: orders).or(Refund.where(client_id: id)).delete_all
    OrderItem.where(order_id: orders).or(OrderItem.where(product_id: Product.where(client_id: id).select(:id)))
             .delete_all
  end

  def billing_contact_changing?
    will_save_change_to_billing_document? || will_save_change_to_billing_email? || will_save_change_to_billing_phone?
  end

  def billing_phone_must_be_valid
    errors.add(:billing_phone, 'informe com DDD, ex.: (31) 99999-9999') unless billing_phone_digits.to_s.length.between?(10, 11)
  end

  def logo_must_be_png_or_jpeg
    errors.add(:logo, 'deve ser PNG, JPG ou AVIF') unless logo.content_type.in?(LOGO_CONTENT_TYPES)
  end

  def logo_must_be_small
    errors.add(:logo, 'deve ter no máximo 2 MB') if logo.byte_size > LOGO_MAX_SIZE
  end

  def clear_shopify_refresh_token
    self.shopify_refresh_token = nil
    self.shopify_token_expires_at = nil
    self.shopify_refresh_token_expires_at = nil
  end

  def generate_slug
    base = name.parameterize.presence || 'cliente'
    candidate = base
    suffix = 1
    while Client.where.not(id: id).exists?(slug: candidate) || LandingPage::RESERVED_PREFIXES.include?(candidate)
      suffix += 1
      candidate = "#{base}-#{suffix}"
    end
    self.slug = candidate
  end
end
