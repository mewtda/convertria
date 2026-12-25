# Namespace do app Busca Frete (Shopify). Tudo do app vive aqui e em tabelas
# busca_frete_*, sem depender do CRM, para ser migrado a um sistema próprio.
module BuscaFrete
  API_VERSION = '2026-07'.freeze
  WHATSAPP_NUMBER = '5516991997608'.freeze

  # Fora do ar por enquanto: sem BUSCA_FRETE_ENABLED=true o app não tem rotas, menu nem tarefas agendadas.
  # O código e as tabelas ficam para poder voltar.
  def self.enabled? = ENV['BUSCA_FRETE_ENABLED'] == 'true'

  def self.active_schedule(jobs)
    enabled? ? jobs : jobs.reject { |name, _job| name.start_with?('busca_frete_') }
  end

  def self.table_name_prefix
    'busca_frete_'
  end

  def self.api_key = ENV.fetch('BUSCA_FRETE_API_KEY', '')
  def self.api_secret = ENV.fetch('BUSCA_FRETE_API_SECRET', '')
  def self.app_handle = ENV.fetch('BUSCA_FRETE_APP_HANDLE', 'busca-frete')
  def self.billing_test? = ENV['BUSCA_FRETE_BILLING_TEST'] == 'true'
  def self.ip_salt = ENV.fetch('BUSCA_FRETE_IP_SALT', 'busca-frete')
  def self.contact_email = ENV.fetch('BUSCA_FRETE_CONTACT_EMAIL', 'contato@mewtda.com.br')
  def self.mail_enabled? = ENV['BUSCA_FRETE_MAIL_ENABLED'] == 'true'

  # Cache/contadores do app. Redis em produção (Heroku, TLS sem verificação
  # como o resto do painel), memória em dev sem Redis e nos testes.
  def self.cache
    @cache ||= if Rails.env.test? || ENV['REDIS_URL'].blank?
                 ActiveSupport::Cache::MemoryStore.new
               else
                 ActiveSupport::Cache::RedisCacheStore.new(
                   url: ENV['REDIS_URL'], namespace: 'busca_frete',
                   ssl_params: { verify_mode: OpenSSL::SSL::VERIFY_NONE }
                 )
               end
  end

  def self.whatsapp_url(shop_domain)
    text = "Olá! Quero um pacote personalizado do Busca Frete para a loja #{shop_domain}"
    "https://wa.me/#{WHATSAPP_NUMBER}?text=#{ERB::Util.url_encode(text)}"
  end
end
