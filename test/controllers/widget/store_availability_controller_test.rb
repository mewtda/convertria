require 'test_helper'

class Widget::StoreAvailabilityControllerTest < ActionDispatch::IntegrationTest
  SHOP = 'fernanda-teste.myshopify.com'.freeze
  ORIGIN = { 'Origin' => 'https://fernanda.com.br' }.freeze

  class FakeShopify
    def initialize(quantities) = @quantities = quantities

    def query(_graphql, variables:)
      raise 'local errado' unless variables[:location].end_with?('/111351529781')

      nodes = @quantities.map do |id, quantity|
        level = quantity && { 'quantities' => [{ 'quantity' => quantity }] }
        { 'legacyResourceId' => id, 'inventoryItem' => { 'inventoryLevel' => level } }
      end
      { 'product' => { 'variants' => { 'nodes' => nodes } } }
    end
  end

  setup { @client = create_client('Fernanda Farah', SHOP) }

  def create_client(name, shop)
    Client.create!(name:, email: "c-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: shop, site_url: 'https://fernanda.com.br')
  end

  def ask(shop: SHOP, product_id: '10', headers: ORIGIN, shopify: FakeShopify.new({ '1' => 3, '2' => 0, '3' => nil }))
    Shopify::Client.stub(:new, ->(*) { shopify }) do
      get '/widget/store_availability', params: { shop:, product_id: }, headers:
    end
  end

  test 'diz só se tem na loja, sem a quantidade' do
    ask
    assert_response :success
    body = response.parsed_body
    assert_equal({ '1' => true, '2' => false, '3' => false }, body['variants'])
    assert_equal 'Loja Belvedere', body['store']['store_name']
    assert_equal '5538998626999', body['whatsapp_number']
    assert_not_includes response.body, 'quantity'
  end

  test 'se a Shopify falhar, a loja e o WhatsApp continuam' do
    ask(shopify: Object.new)
    assert_response :success
    assert_equal({}, response.parsed_body['variants'])
    assert response.parsed_body['whatsapp_number'].present?
  end

  test 'desligada não mostra nada' do
    CustomAutomationSetting.for(@client, 'store_availability').tap { |s| s.enabled = false }.save!
    ask
    assert_equal({ 'active' => false }, response.parsed_body)
  end

  test 'só para a Fernanda Farah e só do site dela' do
    create_client('Outra Loja', 'outra.myshopify.com')
    ask(shop: 'outra.myshopify.com')
    assert_response :not_found
    ask(product_id: 'abc')
    assert_response :not_found
    ask(headers: { 'Origin' => 'https://evil.example' })
    assert_response :forbidden
  end
end
