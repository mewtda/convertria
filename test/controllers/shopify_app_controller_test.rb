require 'test_helper'
require_relative '../services/pre_sale/fake_api'

# Tela da Pré-venda dentro do admin da Shopify (app próprio da loja) e os webhooks de pedido desse app.
class ShopifyAppControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "loja-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo', shopify_access_token: 'shpat')
  end

  def bearer(secret: 'segredo')
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, secret, 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  test 'the page opens inside the Shopify admin with the store app key and no data' do
    get shopify_app_path(shop: @client.shopify_shop_url, embedded: 1)

    assert_response :success
    assert_select "meta[name='shopify-api-key'][content='#{@client.shopify_api_key}']"
    assert_match "frame-ancestors https://#{@client.shopify_shop_url} https://admin.shopify.com", response.headers['Content-Security-Policy']
    assert_nil response.headers['X-Frame-Options']

    get shopify_app_path(shop: 'outra.myshopify.com')
    assert_response :not_found
  end

  test 'data needs a valid session token from the store app' do
    get shopify_app_state_path
    assert_response :unauthorized

    get shopify_app_state_path, headers: bearer(secret: 'outro')
    assert_response :unauthorized
  end

  test 'saving a product returns the pre-sale list' do
    fake = PreSale::FakeApi.new(id: 10, title: 'Vestido', variants: [{ id: 101, title: 'P', inventory_item_id: 'i1', tracked: true, available: {} }])
    PreSale::ShopifyApi.stub(:new, fake) do
      post shopify_app_save_path(10), headers: bearer, as: :json,
                                      params: { location_id: 'gid://shopify/Location/1', items: [{ variant_id: 101, quantity: 4, arrives_on: (Date.current + 5).iso8601, active: true }] }
    end

    assert_response :success
    assert_equal 'Vestido', response.parsed_body.dig('products', 0, 'title')
    assert_equal [[101, 'gid://shopify/Location/1', 4]], fake.adjustments
    assert_equal [shopify_webhooks_url], fake.webhooks
  end

  test 'order webhooks are accepted only with the store app signature' do
    body = { id: 1, line_items: [] }.to_json
    headers = { 'X-Shopify-Shop-Domain' => @client.shopify_shop_url, 'X-Shopify-Topic' => 'orders/create', 'Content-Type' => 'application/json' }
    hmac = Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', 'segredo', body))

    post shopify_webhooks_path, params: body, headers: headers.merge('X-Shopify-Hmac-Sha256' => 'errado')
    assert_response :unauthorized

    assert_enqueued_with(job: PreSale::OrderWebhookJob, args: [@client.id, body]) do
      post shopify_webhooks_path, params: body, headers: headers.merge('X-Shopify-Hmac-Sha256' => hmac)
    end
    assert_response :ok
  end
end
