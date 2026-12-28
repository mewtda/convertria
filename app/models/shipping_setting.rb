# Módulo Frete: contrato dos Correios, medidas, regras, taxas de backup e aparência do widget de cada loja.
# Os nomes default_*, extra_*, display_mode e delivery_format são os que BuscaFrete::PackageBuilder e
# BuscaFrete::RulesEngine esperam.
class ShippingSetting < ApplicationRecord
  # Endereço direto do Convertria: a Shopify não segue redirecionamento para outro domínio na cotação do checkout.
  HOST = 'https://app.convertria.com.br'.freeze
  SERVICES = { '03220' => 'SEDEX', '03298' => 'PAC', '04804' => 'SEDEX Hoje', '03140' => 'SEDEX 12',
               '03158' => 'SEDEX 10', '04227' => 'Mini Envios' }.freeze
  METAFIELD = /\A[\w-]+\.[\w-]+\z/
  MAX_RATES = 20

  belongs_to :client
  has_secure_token :public_token
  has_secure_token :checkout_token, length: 36
  encrypts :correios_access_code

  normalizes :origin_cep, with: ->(v) { v.gsub(/\D/, '').presence }, apply_to_nil: false
  normalizes :correios_user, :correios_postcard, :correios_access_code, with: ->(v) { v.strip.presence }

  validates :origin_cep, format: { with: /\A\d{8}\z/, message: 'precisa ter 8 números' }, allow_nil: true
  validates :default_weight_kg, :default_length_cm, :default_width_cm, :default_height_cm,
            numericality: { greater_than: 0, less_than: 1000 }
  validates :length_metafield, :width_metafield, :height_metafield, format: { with: METAFIELD, message: 'precisa ser como custom.altura' }
  validates :extra_days, numericality: { only_integer: true, in: 0..60 }
  validates :extra_price_fixed, numericality: { in: -1000..1000 }
  validates :extra_price_percent, numericality: { in: -100..500 }
  validates :display_mode, inclusion: { in: BuscaFrete::Setting::DISPLAY_MODES }
  validates :delivery_format, inclusion: { in: BuscaFrete::Setting::DELIVERY_FORMATS }
  validates :title, :button_text, presence: true, length: { maximum: 60 }
  validates :accent_color, format: { with: /\A#\h{6}\z/ }
  validate :known_services, :valid_rates, :checkout_ready

  def configured? = missing.empty?

  # O que falta para cotar nos Correios, em palavras para o painel.
  def missing
    { 'CEP de origem' => origin_cep, 'usuário dos Correios' => correios_user, 'código de acesso à API' => correios_access_code,
      'cartão de postagem' => correios_postcard, 'ao menos um serviço' => correios_services }.select { |_, v| v.blank? }.keys
  end

  # Regras do BuscaFrete::RulesEngine que este módulo não usa: o frete grátis é o da opção fixa da Shopify.
  def hidden_services = []
  def service_renames = {}
  def free_shipping_threshold = nil
  def free_shipping_label = 'Grátis'

  def callback_url = "#{HOST}/shopify/frete/#{checkout_token}"
  def quote_url = "#{HOST}/widget/frete/cotacao"

  private

  def known_services
    errors.add(:correios_services, 'tem um serviço desconhecido') unless correios_services.is_a?(Array) && (correios_services - SERVICES.keys).empty?
  end

  def valid_rates
    errors.add(:fixed_rates, 'precisam de nome, preço e prazo') unless rates_ok?(fixed_rates) { |r| r['deadline'].present? && (r['free_from'].nil? || positive?(r['free_from'])) }
    errors.add(:backup_rates, 'precisam de nome, preço, prazo em dias e região') unless rates_ok?(backup_rates) do |r|
      r['days'].is_a?(Integer) && r['days'].between?(0, 90) && Shipping::Region::NAMES.key?(r['region'])
    end
  end

  def rates_ok?(rates)
    rates.is_a?(Array) && rates.size <= MAX_RATES && rates.all? do |r|
      r.is_a?(Hash) && r['name'].present? && r['name'].length <= 60 && r['price'].is_a?(Numeric) && r['price'] >= 0 && yield(r)
    end
  end

  def positive?(value) = value.is_a?(Numeric) && value.positive?

  def checkout_ready
    errors.add(:base, "Para ligar no checkout, falta: #{missing.join(', ')}.") if checkout_active? && missing.any?
  end
end
