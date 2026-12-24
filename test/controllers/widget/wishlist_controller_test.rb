require 'test_helper'

class Widget::WishlistControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja Favoritos', email: "loja-#{SecureRandom.hex(4)}@example.com", site_url: 'https://loja.com.br',
                             wishlist_secret: 'segredo')
    @origin = { 'Origin' => 'https://www.loja.com.br' }
  end

  def sync(ids:, mode: 'merge', customer_id: '123', signature: OpenSSL::HMAC.hexdigest('SHA256', 'segredo', customer_id), headers: @origin)
    post '/widget/wishlist/sync', params: { shop: @client.slug, customer_id:, signature:, ids:, mode: }, as: :json, headers:
  end

  test 'junta a lista do navegador com a salva e depois troca pela do navegador' do
    sync(ids: %w[1 2])
    assert_response :success
    assert_equal %w[1 2], response.parsed_body['ids']

    sync(ids: %w[2 3 abc])
    assert_equal %w[1 2 3], response.parsed_body['ids']

    sync(ids: %w[3], mode: 'replace')
    assert_equal %w[3], response.parsed_body['ids']
    assert_equal %w[3], @client.customer_wishlists.sole.product_ids
    assert_equal 123, @client.customer_wishlists.sole.shopify_customer_id
  end

  test 'recusa assinatura errada, outro site e loja sem chave' do
    sync(ids: %w[1], signature: 'errada')
    assert_response :forbidden

    sync(ids: %w[1], headers: { 'Origin' => 'https://evil.example' })
    assert_response :forbidden

    @client.update!(wishlist_secret: nil)
    sync(ids: %w[1])
    assert_response :not_found
    assert_equal 0, CustomerWishlist.count
  end

  test 'registra favoritar e desfavoritar de qualquer visitante; cliente só com assinatura válida' do
    post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'add', product_id: '55', visitor_id: 'v1' }, as: :json, headers: @origin
    assert_response :no_content
    post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'remove', product_id: '55', visitor_id: 'v1', customer_id: '123',
                                             signature: OpenSSL::HMAC.hexdigest('SHA256', 'segredo', '123') }, as: :json, headers: @origin
    post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'add', product_id: '56', customer_id: '9', signature: 'x' },
                                   as: :json, headers: @origin
    assert_equal [['add', nil], ['remove', 123], ['add', nil]], @client.wishlist_events.order(:id).pluck(:kind, :shopify_customer_id)

    post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'apagar', product_id: '55' }, as: :json, headers: @origin
    assert_response :unprocessable_entity
    post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'add', product_id: '55' }, as: :json,
                                   headers: { 'Origin' => 'https://evil.example' }
    assert_response :forbidden
  end

  test 'aceita os outros domínios da loja na Shopify, e uma falha na consulta só recusa' do
    @client.update!(shopify_shop_url: 'interno.myshopify.com', shopify_access_token: 'shpat', shopify_api_key: 'k', shopify_api_secret: 's')
    event = lambda do |origin|
      post '/widget/wishlist/event', params: { shop: @client.slug, kind: 'add', product_id: '55' }, as: :json, headers: { 'Origin' => origin }
      response.status
    end
    shopify = Object.new
    def shopify.query(*) = { 'shop' => { 'domains' => [{ 'host' => 'loja-nova.myshopify.com' }, { 'host' => 'www.outra.com.br' }] } }

    Shopify::Client.stub(:new, ->(*) { raise 'fora do ar' }) { assert_equal 403, event.call('https://loja-nova.myshopify.com') }
    Shopify::Client.stub(:new, shopify) do
      assert_equal [204, 204, 403], ['https://loja-nova.myshopify.com', 'https://outra.com.br', 'https://evil.example'].map(&event)
    end
  end
end
