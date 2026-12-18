require 'test_helper'

class Integrations::ShopifyControllerTest < ActionDispatch::IntegrationTest
  FakeResponse = Struct.new(:code, :body) do
    def success? = code.between?(200, 299)
  end

  setup do
    @client = Client.create!(name: 'Mushin', email: "mushin-#{SecureRandom.hex(4)}@example.com",
                             shopify_shop_url: 'mushin-7990.myshopify.com', shopify_access_token: 'shpca_teste')
    @integration = IntegrationUser.create!(client: @client, name: 'Portal', slug: "portal-#{SecureRandom.hex(4)}",
                                           active: true)
    @coupon = 'mutation($d: DiscountCodeBasicInput!) { discountCodeBasicCreate(basicCodeDiscount: $d) { codeDiscountNode { id } userErrors { message } } }'
    @variables = { d: { code: 'MUSH-ABC123', title: 'Mushrooms · Meia',
                        customerGets: { value: { discountAmount: { amount: '39.90' } } } } }
  end

  def fake_post(response, calls)
    lambda do |url, body:, headers:, **|
      calls << [url, JSON.parse(body), headers]
      response
    end
  end

  def post_graphql(query, variables: @variables, token: @integration.api_secret)
    post '/integrations/shopify/graphql', params: { query:, variables:, api_version: '2026-10' }.to_json,
                                          headers: { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' }
  end

  test 'repassa para a Shopify com o token da loja e registra o cupom' do
    calls = []
    shopify = FakeResponse.new(200,
                               { data: { discountCodeBasicCreate: { codeDiscountNode: { id: 'gid://shopify/DiscountCodeNode/9' },
                                                                    userErrors: [] } } }.to_json)
    HTTParty.stub(:post, fake_post(shopify, calls)) { post_graphql(@coupon) }

    assert_response :success
    assert_equal 'gid://shopify/DiscountCodeNode/9',
                 response.parsed_body.dig('data', 'discountCodeBasicCreate', 'codeDiscountNode', 'id')
    assert_equal 'shpca_teste', calls.first.last['X-Shopify-Access-Token']
    assert_equal 'https://mushin-7990.myshopify.com/admin/api/2026-10/graphql.json', calls.first.first
    assert_equal 'MUSH-ABC123', calls.first[1].dig('variables', 'd', 'code')
    call = @client.shopify_proxy_calls.last
    assert_equal %w[discountCodeBasicCreate ok MUSH-ABC123 39.90],
                 [call.operation, call.status, call.summary['code'], call.summary['amount']]
  end

  test 'registra os userErrors da Shopify como erro' do
    shopify = FakeResponse.new(200,
                               { data: { discountCodeBasicCreate: { codeDiscountNode: nil,
                                                                    userErrors: [{ message: 'Code must be unique' }] } } }.to_json)
    HTTParty.stub(:post, fake_post(shopify, [])) { post_graphql(@coupon) }

    assert_response :success
    assert_equal ['error', 'Code must be unique'],
                 [@client.shopify_proxy_calls.last.status, @client.shopify_proxy_calls.last.error_message]
  end

  test 'bloqueia operação fora da lista e quando a ponte está desligada' do
    post_graphql('mutation { productDelete(input: {id: "1"}) { deletedProductId } }', variables: {})
    assert_response :forbidden
    assert_equal 'blocked', @client.shopify_proxy_calls.last.status

    setting = CustomAutomationSetting.for(@client, ShopifyProxy::KIND)
    setting.enabled = false
    setting.save!
    post_graphql(@coupon)
    assert_response :forbidden
    assert_match 'desligada', response.parsed_body.dig('errors', 0, 'message')
  end

  test 'recusa token desconhecido' do
    post_graphql(@coupon, token: 'nope')
    assert_response :unauthorized
  end
end
