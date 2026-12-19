require 'test_helper'

class WishlistsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
  end

  test 'sem favoritos mostra o aviso vazio' do
    get wishlists_path
    assert_response :success
    assert_includes response.body, 'Ninguém favoritou produtos neste período'
    assert_includes response.body, 'Nenhuma cliente logada salvou favoritos ainda'
  end

  test 'mostra números, produtos e clientes, filtra quem não comprou e exporta a planilha' do
    Product.create!(client: @client, shopify_product_id: '111', shopify_variant_id: 'v1', shopify_product_name: 'Moletom Azul', sku: 'MA')
    @client.customers.create!(shopify_customer_id: '42', name: 'Ana Souza', email: 'ana@example.com', phone: '11999990000')
    @client.wishlist_events.create!(kind: 'add', shopify_product_id: '111', visitor_id: 'v-1', created_at: Time.current)
    @client.wishlist_events.create!(kind: 'add', shopify_product_id: '222', visitor_id: 'v-2', created_at: Time.current)
    @client.wishlist_events.create!(kind: 'remove', shopify_product_id: '222', visitor_id: 'v-2', created_at: Time.current)
    @client.customer_wishlists.create!(shopify_customer_id: 42, product_ids: %w[111], shopify_error: 'ACCESS_DENIED: write_customers')

    get wishlists_path
    assert_response :success
    assert_includes response.body, 'Moletom Azul'
    assert_includes response.body, 'Ana Souza'
    assert_includes response.body, 'write_customers'

    get wishlists_path(so: 'nao_comprou')
    assert_includes response.body, 'Ana Souza'

    get wishlists_path(format: :csv)
    assert_response :success
    assert_equal 'text/csv', response.media_type
    assert_includes response.body, 'Ana Souza;ana@example.com;11999990000;42;1;Moletom Azul;Não'
  end
end
