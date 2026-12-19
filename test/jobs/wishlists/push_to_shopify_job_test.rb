require 'test_helper'

class Wishlists::PushToShopifyJobTest < ActiveSupport::TestCase
  class FakeShopify
    attr_reader :calls

    def initialize(response) = (@response = response; @calls = [])

    def query(query, variables:)
      @calls << [query, variables]
      raise @response if @response.is_a?(Exception)

      @response
    end
  end

  setup do
    @client = Client.create!(name: 'Loja Fav Job', email: "loja-#{SecureRandom.hex(4)}@example.com")
    @wishlist = @client.customer_wishlists.create!(shopify_customer_id: 77, product_ids: %w[1 2])
  end

  test 'grava a lista de produtos no metafield da cliente' do
    shopify = FakeShopify.new({ 'metafieldsSet' => { 'userErrors' => [] } })
    Wishlists::PushToShopifyJob.perform_now(@wishlist.id, shopify:)

    metafield = shopify.calls.sole.last[:m].sole
    assert_equal 'gid://shopify/Customer/77', metafield[:ownerId]
    assert_equal 'list.product_reference', metafield[:type]
    assert_equal %w[gid://shopify/Product/1 gid://shopify/Product/2], JSON.parse(metafield[:value])
    assert @wishlist.reload.shopify_synced_at
    assert_nil @wishlist.shopify_error
  end

  test 'lista vazia apaga o metafield; erro de permissão fica guardado' do
    @wishlist.update_columns(product_ids: [])
    shopify = FakeShopify.new({ 'metafieldsDelete' => { 'userErrors' => [] } })
    Wishlists::PushToShopifyJob.perform_now(@wishlist.id, shopify:)
    assert_includes shopify.calls.sole.first, 'metafieldsDelete'

    Wishlists::PushToShopifyJob.perform_now(@wishlist.id, shopify: FakeShopify.new(StandardError.new('Erros GraphQL: Access denied')))
    assert_equal 'Erros GraphQL: Access denied', @wishlist.reload.shopify_error
  end
end
