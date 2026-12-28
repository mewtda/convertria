require_relative 'busca_frete_test_helper'

module ShippingTestHelper
  CORREIOS = 'https://api.correios.com.br'.freeze
  JSON_HEADERS = { 'Content-Type' => 'application/json' }.freeze

  def shipping_client(**attrs)
    shop = "loja-#{SecureRandom.hex(4)}.myshopify.com"
    Client.create!({ name: "Loja #{SecureRandom.hex(3)}", email: "loja-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: shop,
                     site_url: 'https://www.loja.com.br', shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo',
                     shopify_access_token: 'shpat', shopify_app_modules: %w[frete] }.merge(attrs))
  end

  def shipping_setting(client = shipping_client, **attrs)
    client.create_shipping_setting!({ origin_cep: '32433-022', correios_user: 'usuario', correios_access_code: 'codigo', correios_postcard: '0079',
                                      widget_active: true, backup_rates: [backup('SEDEX', 39.9, 5, 'todas')] }.merge(attrs))
  end

  def backup(name, price, days, region) = { name:, price:, days:, region: }

  def stub_correios(prices: { '03220' => '24,90', '03298' => '18,39' }, days: { '03220' => 2, '03298' => 6 })
    stub_request(:post, "#{CORREIOS}/token/v1/autentica/cartaopostagem")
      .to_return(status: 201, headers: JSON_HEADERS, body: { token: 'tok', cartaoPostagem: { contrato: '9912', dr: 20 } }.to_json)
    prices.each { |code, price| stub_request(:get, %r{#{CORREIOS}/preco/v1/nacional/#{code}}).to_return(headers: JSON_HEADERS, body: { pcFinal: price }.to_json) }
    days.each { |code, term| stub_request(:get, %r{#{CORREIOS}/prazo/v1/nacional/#{code}}).to_return(headers: JSON_HEADERS, body: { prazoEntrega: term }.to_json) }
  end

  def stub_correios_down = stub_request(:any, /#{CORREIOS}/).to_return(status: 503, body: 'fora')

  def stub_address(body = { bairro: 'Savassi', localidade: 'Belo Horizonte', uf: 'MG' })
    stub_request(:get, %r{viacep.com.br/ws/}).to_return(headers: JSON_HEADERS, body: body.to_json)
  end

  def stub_shopify(data = { nodes: [] })
    stub_request(:post, %r{myshopify.com/admin/api/.+/graphql.json}).to_return(headers: JSON_HEADERS, body: { data: }.to_json)
  end

  def item(**attrs) = { 'product_id' => '1', 'variant_id' => '2', 'quantity' => 1, 'grams' => 500, 'price_cents' => 10_000 }.merge(attrs.stringify_keys)
end

class ActiveSupport::TestCase
  include ShippingTestHelper
end
