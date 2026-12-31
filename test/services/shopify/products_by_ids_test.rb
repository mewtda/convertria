require 'test_helper'

class Shopify::ProductsByIdsTest < ActiveSupport::TestCase
  class FakeShopify
    attr_reader :queries

    def initialize(nodes_per_query)
      @nodes_per_query = nodes_per_query
      @queries = []
    end

    def query(graphql)
      @queries << graphql
      { 'nodes' => @nodes_per_query.shift }
    end
  end

  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
  end

  def node(id, status: 'ACTIVE', url: 'https://loja.com/products/x')
    { 'legacyResourceId' => id.to_s, 'handle' => "produto-#{id}", 'title' => 'Vestido', 'status' => status,
      'onlineStoreUrl' => url, 'featuredImage' => { 'url' => 'https://cdn.shopify.com/p.jpg' },
      'variants' => { 'nodes' => [{ 'legacyResourceId' => '101', 'title' => 'M', 'availableForSale' => true,
                                    'inventoryPolicy' => 'DENY', 'sellableOnlineQuantity' => 1,
                                    'inventoryItem' => { 'tracked' => true }, 'image' => nil }] } }
  end

  test 'maps products by id in the same shape as the storefront product json' do
    shopify = FakeShopify.new([[node(10), nil, node(12, status: 'DRAFT', url: nil)]])
    result = Shopify::ProductsByIds.new(@client, shopify:).call([10, 11, 12])

    assert_equal 'produto-10', result[10]['handle']
    assert result[10]['live']
    assert_equal [{ 'id' => 101, 'title' => 'M', 'available' => true, 'featured_image' => nil }], result[10]['variants']
    assert result.key?(11)
    assert_nil result[11]
    refute result[12]['live']
  end

  def available?(**fields)
    product = node(10)
    variant = product['variants']['nodes'].first
    variant.merge!('inventoryPolicy' => 'DENY', 'sellableOnlineQuantity' => 0, 'inventoryItem' => { 'tracked' => true })
    variant.merge!(fields.transform_keys(&:to_s))
    result = Shopify::ProductsByIds.new(@client, shopify: FakeShopify.new([[product]])).call([10])
    result[10]['variants'].first['available']
  end

  test 'stock only in a place that does not sell online is not available' do
    refute available?(availableForSale: true, sellableOnlineQuantity: 0)
  end

  test 'is available with stock to sell online' do
    assert available?(availableForSale: true, sellableOnlineQuantity: 2)
  end

  test 'is available without online stock when it sells past zero or stock is not tracked' do
    assert available?(availableForSale: true, inventoryPolicy: 'CONTINUE')
    assert available?(availableForSale: true, inventoryItem: { 'tracked' => false })
  end

  test 'is not available when Shopify says it is not for sale' do
    refute available?(availableForSale: false, sellableOnlineQuantity: 2)
  end

  test 'queries in batches' do
    ids = (1..15).to_a
    shopify = FakeShopify.new([ids.first(10).map { |id| node(id) }, ids.last(5).map { |id| node(id) }])
    result = Shopify::ProductsByIds.new(@client, shopify:).call(ids)

    assert_equal 2, shopify.queries.size
    assert_equal ids, result.keys
  end
end
