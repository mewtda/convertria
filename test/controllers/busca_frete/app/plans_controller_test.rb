require_relative '../../../busca_frete_test_helper'

class BuscaFrete::App::PlansControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = bf_client
    @auth = { 'Authorization' => "Bearer #{session_token_for(@client.shop_domain)}", 'Accept' => 'application/json' }
    stub_request(:post, %r{graphql.json}).with { |r| r.body.include?('activeSubscriptions') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { currentAppInstallation: { activeSubscriptions: [{ id: 'gid://1', name: 'Busca Frete Básico', status: 'ACTIVE', currentPeriodEnd: @client.cycle_ends_at.iso8601, createdAt: 1.day.ago.iso8601 }] } } }.to_json)
  end

  test 'lista os planos e o personalizado' do
    get "/busca_frete/app/plans?shop=#{@client.shop_domain}&id_token=#{session_token_for(@client.shop_domain)}"
    assert_response :success
    assert_includes response.body, 'US$ 19,90'
    assert_includes response.body, 'wa.me/5516991997608'
  end

  test 'assinar devolve o link para abrir fora do iframe' do
    stub_request(:post, %r{graphql.json}).with { |r| r.body.include?('partnerDevelopment') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { shop: { plan: { partnerDevelopment: true } } } }.to_json)
    stub_request(:post, %r{graphql.json}).with { |r| r.body.include?('appSubscriptionCreate') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { appSubscriptionCreate: { confirmationUrl: 'https://confirm', userErrors: [] } } }.to_json)
    post '/busca_frete/app/plans/avancado', headers: @auth
    assert_equal 'https://confirm', response.parsed_body['redirect_top']
  end

  test 'plano inexistente' do
    post '/busca_frete/app/plans/gratis', headers: @auth
    assert_response :not_found
  end
end
