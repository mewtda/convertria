require_relative '../../../busca_frete_test_helper'

class BuscaFrete::App::SettingsPagesTest < ActionDispatch::IntegrationTest
  setup do
    @client = bf_client
    @auth = { 'Authorization' => "Bearer #{session_token_for(@client.shop_domain)}", 'Accept' => 'application/json' }
  end

  def page(path) = get("#{path}?shop=#{@client.shop_domain}&id_token=#{session_token_for(@client.shop_domain)}")

  test 'páginas renderizam' do
    %w[providers rules appearance installation attempts].each do |p|
      page("/busca_frete/app/#{p}")
      assert_response :success, p
    end
  end

  test 'salvar provedor com token vazio mantém o salvo' do
    bf_credential(@client, 'frenet')
    post '/busca_frete/app/providers/frenet', headers: @auth, params: { enabled: 'true', credentials: { token: '' } }
    assert_response :success
    assert_equal 'frenet-token', @client.credential_for('frenet')['token']
  end

  test 'ativar provedor sem token dá erro' do
    post '/busca_frete/app/providers/mandae', headers: @auth, params: { enabled: 'true', credentials: { token: '' } }
    assert_response :unprocessable_entity
  end

  test 'provedor desconhecido' do
    post '/busca_frete/app/providers/sedex-magico', headers: @auth, params: { enabled: 'true' }
    assert_response :not_found
  end

  test 'testar conexão grava o resultado e os serviços conhecidos' do
    bf_credential(@client, 'frenet')
    @client.setting.update!(origin_cep: '14800000')
    stub_request(:post, 'https://api.frenet.com.br/shipping/quote').to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { ShippingSevicesArray: [{ ServiceCode: '03220', ServiceDescription: 'SEDEX', Carrier: 'Correios', ShippingPrice: 30, DeliveryTime: 2, Error: false }] }.to_json)
    post '/busca_frete/app/providers/frenet/test', headers: @auth
    assert_response :success
    cred = @client.credential_for('frenet')
    assert cred.last_test_ok
    assert_equal 'frenet:03220', "#{cred.known_services.first['provider']}:#{cred.known_services.first['code']}"
  end

  test 'regras aceitam número no padrão brasileiro' do
    post '/busca_frete/app/rules', headers: @auth, params: {
      origin_cep: '14800-000', extra_days: '2', extra_price_fixed: '1.234,56', extra_price_percent: '10,5',
      display_mode: 'cheapest', delivery_format: 'date', free_shipping_threshold: '299,90', free_shipping_label: 'Grátis',
      default_weight_kg: '0,5', default_length_cm: '20', default_width_cm: '15', default_height_cm: '5',
      include_cart_on_product: 'true', hidden_services: ['frenet:03298'], service_renames: { 'frenet:03220' => ' Expressa ' }
    }
    assert_response :success
    s = @client.setting.reload
    assert_equal BigDecimal('1234.56'), s.extra_price_fixed
    assert_equal BigDecimal('10.5'), s.extra_price_percent
    assert_equal BigDecimal('299.9'), s.free_shipping_threshold
    assert_equal BigDecimal('0.5'), s.default_weight_kg
    assert s.include_cart_on_product
    assert_equal ['frenet:03298'], s.hidden_services
    assert_equal({ 'frenet:03220' => 'Expressa' }, s.service_renames)
  end

  test 'frete grátis vazio desliga' do
    @client.setting.update!(free_shipping_threshold: 100)
    post '/busca_frete/app/rules', headers: @auth, params: { free_shipping_threshold: '' }
    assert_nil @client.setting.reload.free_shipping_threshold
  end

  test 'detalhe da tentativa da própria loja' do
    attempt = @client.quote_attempts.create!(origin: 'drawer', destination_cep: '01310100', outcome: 'success',
                                             items: [{ 'product_id' => '1', 'variant_id' => '2', 'quantity' => 1, 'grams' => 300, 'price_cents' => 5000 }],
                                             options_returned: [{ 'name' => 'PAC', 'carrier' => 'Correios', 'price_formatted' => 'R$ 20,00', 'delivery_label' => 'Até 5 dias úteis' }])
    attempt.provider_results.create!(provider: 'frenet', ok: true, raw_services: [{ 'name' => 'PAC', 'price' => '20.0', 'days' => 5 }])
    page("/busca_frete/app/attempts/#{attempt.id}")
    assert_response :success
    assert_includes response.body, 'R$ 20,00'
  end

  test 'tentativa de outra loja não aparece' do
    other = bf_client.quote_attempts.create!(origin: 'product', destination_cep: '01310100', outcome: 'success')
    page("/busca_frete/app/attempts/#{other.id}")
    assert_response :not_found
  end

  test 'parser de números brasileiros' do
    parse = BuscaFrete::App::RulesController.method(:decimal)
    assert_equal BigDecimal('1500'), parse.call('1.500')
    assert_equal BigDecimal('1234567'), parse.call('1.234.567')
    assert_equal BigDecimal('200'), parse.call('R$ 200,00')
    assert_equal BigDecimal('10.5'), parse.call('10.5')
    assert_equal BigDecimal('-5'), parse.call('-5')
    assert_nil parse.call('')
    assert_raises(ArgumentError) { parse.call('abc') }
  end

  test 'número ilegível não é salvo e responde erro' do
    @client.setting.update!(free_shipping_threshold: 100)
    post '/busca_frete/app/rules', headers: @auth, params: { free_shipping_threshold: 'duzentos' }
    assert_response :unprocessable_entity
    assert_equal BigDecimal('100'), @client.setting.reload.free_shipping_threshold
  end

  test 'acréscimo em branco vira zero em vez de erro 500' do
    post '/busca_frete/app/rules', headers: @auth, params: { extra_price_fixed: '', extra_price_percent: '' }
    assert_response :success
    assert_equal 0, @client.setting.reload.extra_price_fixed
  end
end
