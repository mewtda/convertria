require_relative '../../busca_frete_test_helper'

class BuscaFrete::TokenRefreshTest < ActiveSupport::TestCase
  setup do
    @client = bf_client(access_token: 'shpat_velho', refresh_token: 'shprt_velho',
                        access_token_expires_at: 2.minutes.from_now, refresh_token_expires_at: 80.days.from_now)
    @token_url = "https://#{@client.shop_domain}/admin/oauth/access_token"
    @graphql_url = "https://#{@client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json"
  end

  def stub_refresh(status: 200)
    stub_request(:post, @token_url).to_return(
      status: status, headers: { 'Content-Type' => 'application/json' },
      body: { access_token: 'shpat_novo', expires_in: 3600, refresh_token: 'shprt_novo', refresh_token_expires_in: 7_776_000 }.to_json
    )
  end

  test 'token perto de expirar é renovado com o refresh token antes da chamada' do
    stub_refresh
    stub_request(:post, @graphql_url).with(headers: { 'X-Shopify-Access-Token' => 'shpat_novo' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: { ok: true } }.to_json)

    assert_equal({ 'ok' => true }, BuscaFrete::ShopifyGraphql.new(@client).query('{ ok }'))
    assert_requested(:post, @token_url) do |req|
      body = JSON.parse(req.body)
      body['grant_type'] == 'refresh_token' && body['refresh_token'] == 'shprt_velho'
    end
    @client.reload
    assert_equal 'shpat_novo', @client.access_token
    assert_equal 'shprt_novo', @client.refresh_token
  end

  test '401 força renovação e tenta de novo uma vez' do
    @client.update!(access_token_expires_at: 50.minutes.from_now)
    stub_refresh
    stub_request(:post, @graphql_url).with(headers: { 'X-Shopify-Access-Token' => 'shpat_velho' }).to_return(status: 401)
    stub_request(:post, @graphql_url).with(headers: { 'X-Shopify-Access-Token' => 'shpat_novo' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: { ok: true } }.to_json)

    assert_equal({ 'ok' => true }, BuscaFrete::ShopifyGraphql.new(@client).query('{ ok }'))
  end

  test 'refresh recusado limpa o token (próximo acesso ao admin troca de novo) e levanta erro' do
    stub_refresh(status: 400)
    assert_raises(BuscaFrete::ShopifyGraphql::Error) { BuscaFrete::ShopifyGraphql.new(@client).query('{ ok }') }
    assert_nil @client.reload.access_token
  end

  test 'token antigo sem data de expiração continua sendo usado' do
    @client.update!(access_token_expires_at: nil, refresh_token: nil)
    stub_request(:post, @graphql_url).with(headers: { 'X-Shopify-Access-Token' => 'shpat_velho' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: { ok: true } }.to_json)
    assert_equal({ 'ok' => true }, BuscaFrete::ShopifyGraphql.new(@client).query('{ ok }'))
  end
end
