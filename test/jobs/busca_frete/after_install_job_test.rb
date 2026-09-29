require_relative '../../busca_frete_test_helper'

class BuscaFrete::AfterInstallJobTest < ActiveSupport::TestCase
  test 'grava dados da loja e cria definições de metafield de dimensões' do
    client = bf_client(status: 'pending_plan')
    url = "https://#{client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json"
    stub_request(:post, url).with { |req| req.body.include?('partnerDevelopment') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { shop: { name: 'Loja', email: 'dono@loja.com', plan: { partnerDevelopment: true } } } }.to_json)
    definitions = stub_request(:post, url).with { |req| req.body.include?('metafieldDefinitionCreate') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { metafieldDefinitionCreate: { userErrors: [] } } }.to_json)

    BuscaFrete::AfterInstallJob.perform_now(client.id)

    client.reload
    assert_equal 'Loja', client.shop_name
    assert_equal 'dono@loja.com', client.shop_email
    assert client.dev_store
    assert_requested definitions, times: 3
  end
end
