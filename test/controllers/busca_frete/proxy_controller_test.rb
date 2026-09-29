require_relative '../../busca_frete_test_helper'

class BuscaFrete::ProxyControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = bf_client
    @client.setting.update!(origin_cep: '14800000')
    bf_credential(@client, 'frenet')
    stub_request(:post, %r{/admin/api/.+/graphql.json}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: { nodes: [] } }.to_json)
    stub_request(:post, 'https://api.frenet.com.br/shipping/quote').to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { ShippingSevicesArray: [{ ServiceCode: '1', ServiceDescription: 'PAC', Carrier: 'Correios', ShippingPrice: 20, DeliveryTime: 5, Error: false }] }.to_json)
  end

  def quote_path(query) = "/busca_frete/proxy/quote?#{query.to_query}"

  test 'cotação assinada' do
    post quote_path(signed_proxy_query(@client.shop_domain)), as: :json,
         params: { origin: 'cart', cep: '01310100', vid: 'abcdefgh', items: [{ product_id: 1, variant_id: 2, quantity: 1, grams: 300, price_cents: 5000 }] }
    assert_response :success
    assert_equal 'PAC', response.parsed_body['options'][0]['name']
    assert_equal 'cart', @client.quote_attempts.last.origin
  end

  test 'assinatura inválida' do
    post quote_path(signed_proxy_query(@client.shop_domain).merge('signature' => 'x')), as: :json, params: { cep: '01310100' }
    assert_response :unauthorized
  end

  test 'loja desconhecida' do
    post quote_path(signed_proxy_query('nao-existe.myshopify.com')), as: :json, params: { cep: '01310100' }
    assert_response :not_found
    assert_equal({ 'hidden' => true }, response.parsed_body)
  end

  test 'settings indica se a calculadora aparece' do
    get "/busca_frete/proxy/settings?#{signed_proxy_query(@client.shop_domain).to_query}"
    assert response.parsed_body['active']
    @client.update!(status: 'quota_exceeded')
    get "/busca_frete/proxy/settings?#{signed_proxy_query(@client.shop_domain).to_query}"
    assert_not response.parsed_body['active']
  end
end
