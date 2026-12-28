require_relative '../shipping_test_helper'

class ShippingControllersTest < ActionDispatch::IntegrationTest
  ORIGIN = { 'Origin' => 'https://www.loja.com.br' }.freeze

  setup do
    @client = shipping_client
    @setting = shipping_setting(@client, checkout_active: true)
    stub_address
    stub_shopify
  end

  def checkout(items: [{ product_id: 1, variant_id: 2, quantity: 1, grams: 500, price: 10_000, requires_shipping: true }], cep: '30130-010',
               country: 'BR', secret: 'segredo', token: @setting.checkout_token)
    body = { rate: { destination: { country:, postal_code: cep }, items:, currency: 'BRL' } }.to_json
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', secret, body))
    post "/shopify/frete/#{token}", params: body, headers: { 'Content-Type' => 'application/json', 'X-Shopify-Hmac-Sha256' => signature }
  end

  test 'checkout: devolve as opções em centavos' do
    stub_correios
    travel_to(Time.zone.local(2026, 10, 22, 12)) { checkout } # quinta-feira
    assert_response :success
    assert_equal [{ 'service_name' => 'PAC · 6 dias úteis', 'service_code' => 'correios:03298', 'description' => 'Estimativa de entrega 30/10', 'currency' => 'BRL', 'total_price' => '1839' },
                  { 'service_name' => 'SEDEX · 2 dias úteis', 'service_code' => 'correios:03220', 'description' => 'Estimativa de entrega 26/10', 'currency' => 'BRL', 'total_price' => '2490' }],
                 response.parsed_body['rates']
  end

  test 'checkout: Correios fora devolve a taxa de backup; sem cadastro, 404 para a Shopify usar a dela' do
    stub_correios_down
    checkout
    assert_equal ['SEDEX · 5 dias úteis', '3990'], response.parsed_body['rates'].sole.values_at('service_name', 'total_price')

    @setting.update_columns(backup_rates: [])
    checkout
    assert_response :not_found
  end

  test 'checkout: erro inesperado nosso também vira taxa de backup' do
    Shipping::Quote.stub(:new, ->(*) { raise 'quebrou' }) { checkout }
    assert_response :success
    assert_equal 'SEDEX · 5 dias úteis', response.parsed_body['rates'].sole['service_name']
  end

  test 'checkout: só com assinatura e token certos, para o Brasil e com algo para enviar' do
    checkout(secret: 'outro')
    assert_response :unauthorized
    checkout(token: 'nao-existe')
    assert_response :not_found
    checkout(country: 'US')
    assert_equal [], response.parsed_body['rates']
    checkout(items: [{ product_id: 1, quantity: 1, grams: 0, price: 100, requires_shipping: false }])
    assert_equal [], response.parsed_body['rates']
    @client.update!(shopify_app_modules: [])
    checkout
    assert_equal [], response.parsed_body['rates']
  end

  def widget(headers: ORIGIN, **params)
    post '/widget/frete/cotacao', params: { token: @setting.public_token, cep: '30130-010', items: [item], source: 'product' }.merge(params), as: :json, headers:
  end

  test 'widget: cota para o site da loja' do
    stub_correios
    widget
    assert_response :success
    assert_equal ['Savassi, Belo Horizonte - MG', false, %w[PAC SEDEX]],
                 response.parsed_body.then { |b| [b['address'], b['backup'], b['options'].pluck('name')] }
  end

  test 'widget: recusa outros sites, CEP inválido, itens inválidos e widget desligado' do
    widget(headers: { 'Origin' => 'https://evil.example' })
    assert_response :forbidden
    widget(cep: '1')
    assert_response :unprocessable_entity
    widget(items: [])
    assert_response :unprocessable_entity
    @setting.update!(widget_active: false)
    widget
    assert_response :not_found
  end

  def bearer
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, 'segredo', 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  def panel(action, params = {}) = post("/shopify/apps/#{@client.slug}/frete/#{action}", params:, headers: bearer, as: :json)

  test 'painel: abre, exige o módulo e nunca devolve o código dos Correios' do
    get "/shopify/apps/#{@client.slug}/frete"
    assert_response :success
    get "/shopify/apps/#{@client.slug}/frete/dados"
    assert_response :unauthorized
    get "/shopify/apps/#{@client.slug}/frete/dados", headers: bearer
    assert_response :success
    assert_no_match 'codigo"', response.body
    assert response.parsed_body.dig('settings', 'correios_access_code_saved')

    @client.update!(shopify_app_modules: [])
    get "/shopify/apps/#{@client.slug}/frete/dados", headers: bearer
    assert_response :forbidden
  end

  test 'painel: salvar publica na loja as opções fixas e o backup, e mantém o código em branco' do
    published = nil
    api = Object.new
    api.define_singleton_method(:save_shop_setting) { |key, value| published = [key, value] }
    VariantMedia::ShopifyApi.stub(:new, api) do
      panel('configuracoes', settings: { title: 'Frete', correios_access_code: '', correios_services: %w[03220],
                                         fixed_rates: [{ name: 'Econômico', price: '25,00', free_from: '899', deadline: '5 a 8 dias úteis' }],
                                         backup_rates: [{ name: 'SEDEX', price: '45.5', days: '7', region: 'norte' }] })
    end
    assert_response :success
    assert_equal 'codigo', @setting.reload.correios_access_code
    assert_equal 'frete', published[0]
    assert_equal [{ nome: 'Econômico', preco: 25.0, gratis_de: 899.0, prazo: '5 a 8 dias úteis' }], published[1][:fixas]
    assert_equal [{ nome: 'SEDEX', preco: 45.5, dias: 7, regiao: 'norte' }], published[1][:backup]
  end

  test 'painel: se a Shopify recusar, nada é salvo' do
    api = Object.new
    api.define_singleton_method(:save_shop_setting) { |*| raise VariantMedia::ShopifyApi::Error, 'sem acesso' }
    VariantMedia::ShopifyApi.stub(:new, api) { panel('configuracoes', settings: { title: 'Outro', backup_rates: [], fixed_rates: [] }) }
    assert_response :unprocessable_entity
    assert_equal 'Calcule o frete e o prazo', @setting.reload.title
  end

  test 'painel: checkout só liga com Correios, mesmo sem taxa de backup, e volta atrás se a Shopify recusar' do
    @setting.update!(checkout_active: false, backup_rates: [], correios_user: nil)
    panel('ligar', target: 'checkout', active: true)
    assert_response :unprocessable_entity
    assert_match 'usuário dos Correios', response.parsed_body['error']

    @setting.reload.update!(correios_user: 'usuario')
    stub_shopify(carrierServiceCreate: { carrierService: nil, userErrors: [{ message: 'plano sem suporte' }] })
    panel('ligar', target: 'checkout', active: true)
    assert_match 'plano sem suporte', response.parsed_body['error']
    assert_not @setting.reload.checkout_active?

    stub_shopify(carrierServiceCreate: { carrierService: { id: 'gid://shopify/DeliveryCarrierService/1' }, userErrors: [] })
    panel('ligar', target: 'checkout', active: true)
    assert_response :success
    assert @setting.reload.checkout_active?
    assert_equal 'gid://shopify/DeliveryCarrierService/1', @setting.carrier_service_gid
  end

  test 'painel: simulador mostra o motivo quando cai no backup' do
    stub_correios_down
    panel('simular', cep: '30130010', weight_kg: '0,5')
    assert_equal %w[backup simulator], [response.parsed_body['outcome'], @client.shipping_quotes.sole.source]
    assert_match '503', response.parsed_body['error']
  end
end
