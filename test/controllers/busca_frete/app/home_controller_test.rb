require_relative '../../../busca_frete_test_helper'

class BuscaFrete::App::HomeControllerTest < ActionDispatch::IntegrationTest
  test 'sem token: redireciona para o bounce mantendo o destino' do
    get '/busca_frete/app?shop=loja.myshopify.com&host=abc'
    assert_response :redirect
    assert_match %r{/busca_frete/app/bounce}, response.location
    assert_includes CGI.unescape(response.location), 'shopify-reload=/busca_frete/app?host=abc&shop=loja.myshopify.com'
  end

  test 'com id_token: renderiza o início, liberado para iframe do admin' do
    client = bf_client
    get "/busca_frete/app?shop=#{client.shop_domain}&id_token=#{session_token_for(client.shop_domain)}"
    assert_response :success
    assert_includes response.body, 'Uso do ciclo'
    assert_nil response.headers['X-Frame-Options']
    assert_includes response.headers['Content-Security-Policy'], "https://#{client.shop_domain}"
  end

  test 'sem plano: vai para planos' do
    client = bf_client(status: 'pending_plan', plan_key: nil)
    stub_request(:post, %r{graphql.json}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                                                    body: { data: { currentAppInstallation: { activeSubscriptions: [] } } }.to_json)
    get "/busca_frete/app?shop=#{client.shop_domain}&id_token=#{session_token_for(client.shop_domain)}"
    assert_redirected_to %r{/busca_frete/app/plans}
  end

  test 'fetch sem token recebe 401 com header de retry' do
    get '/busca_frete/app', headers: { 'Accept' => 'application/json' }
    assert_response :unauthorized
    assert_equal '1', response.headers['X-Shopify-Retry-Invalid-Session-Request']
  end
end
