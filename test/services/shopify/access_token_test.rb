require 'test_helper'

class Shopify::AccessTokenTest < ActiveSupport::TestCase
  FakeResponse = Struct.new(:code, :parsed_response) do
    def success? = code.between?(200, 299)
  end

  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com",
                             shopify_shop_url: "loja-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: 'key', shopify_api_secret: 'secret')
  end

  def token_body(access: 'novo', refresh: 'shprt_novo')
    { 'access_token' => access, 'refresh_token' => refresh, 'expires_in' => 3600,
      'refresh_token_expires_in' => 7_776_000, 'scope' => 'read_orders' }
  end

  def with_post(response)
    calls = []
    fake = lambda do |url, **opts|
      calls << [url, opts[:body]]
      response
    end
    HTTParty.stub(:post, fake) { yield calls }
  end

  test 'troca o code por um token que expira e guarda o par' do
    with_post(FakeResponse.new(200, token_body)) do |calls|
      Shopify::AccessToken.from_code!(@client, shop: @client.shopify_shop_url, code: 'abc')

      url, body = calls.first
      assert_equal "https://#{@client.shopify_shop_url}/admin/oauth/access_token", url
      assert_equal({ code: 'abc', expiring: 1, client_id: 'key', client_secret: 'secret' }, body)
    end

    @client.reload
    assert_equal 'shprt_novo', @client.shopify_refresh_token
    assert_in_delta 1.hour.from_now, @client.shopify_token_expires_at, 5
    assert_in_delta 90.days.from_now, @client.shopify_refresh_token_expires_at, 5
    assert_equal 'novo', @client.shopify_access_token
  end

  test 'token perto de vencer é renovado com o refresh token, que também muda' do
    @client.update_columns(shopify_access_token: 'velho', shopify_refresh_token: 'shprt_velho',
                           shopify_token_expires_at: 1.minute.from_now)

    with_post(FakeResponse.new(200, token_body)) do |calls|
      assert_equal 'novo', @client.shopify_access_token
      expected = { grant_type: 'refresh_token', refresh_token: 'shprt_velho', client_id: 'key', client_secret: 'secret' }
      assert_equal expected, calls.first.last
    end
    assert_equal 'shprt_novo', @client.reload.shopify_refresh_token
  end

  test 'token ainda válido não chama a Shopify' do
    @client.update_columns(shopify_access_token: 'atual', shopify_refresh_token: 'shprt',
                           shopify_token_expires_at: 30.minutes.from_now)

    HTTParty.stub(:post, ->(*) { flunk 'não deveria renovar' }) do
      assert_equal 'atual', @client.shopify_access_token
    end
  end

  test 'loja com token antigo (sem refresh) segue igual' do
    @client.update_columns(shopify_access_token: 'shpat_antigo')

    HTTParty.stub(:post, ->(*) { flunk 'não deveria renovar' }) do
      assert_equal 'shpat_antigo', @client.shopify_access_token
    end
  end

  test 'falha na renovação devolve o token atual sem quebrar' do
    @client.update_columns(shopify_access_token: 'velho', shopify_refresh_token: 'shprt_velho',
                           shopify_token_expires_at: 1.minute.ago)

    with_post(FakeResponse.new(401, { 'error' => 'invalid_request' })) do
      assert_equal 'velho', @client.shopify_access_token
    end
    assert_equal 'shprt_velho', @client.reload.shopify_refresh_token
  end

  test 'migra o token antigo para um que expira' do
    @client.update_columns(shopify_access_token: 'shpat_antigo')

    with_post(FakeResponse.new(200, token_body)) do |calls|
      Shopify::AccessToken.migrate!(@client)
      body = calls.first.last
      assert_equal Shopify::AccessToken::TOKEN_EXCHANGE, body[:grant_type]
      assert_equal 'shpat_antigo', body[:subject_token]
      assert_equal 1, body[:expiring]
    end
    assert_equal 'shprt_novo', @client.reload.shopify_refresh_token
  end

  test 'token colado à mão no admin apaga o refresh token' do
    @client.update_columns(shopify_access_token: 'velho', shopify_refresh_token: 'shprt',
                           shopify_token_expires_at: 30.minutes.from_now)

    @client.update!(shopify_access_token: 'shpat_manual')

    @client.reload
    assert_nil @client.shopify_refresh_token
    assert_nil @client.shopify_token_expires_at
    assert_equal 'shpat_manual', @client.shopify_access_token
  end
end
