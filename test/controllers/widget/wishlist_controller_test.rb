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
end
