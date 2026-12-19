require 'test_helper'

class Wishlists::ReportTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja Fav Relatorio', email: "loja-#{SecureRandom.hex(4)}@example.com")
    Product.create!(client: @client, shopify_product_id: '10', shopify_variant_id: '101', shopify_product_name: 'Moletom', sku: 'M1')
    Product.create!(client: @client, shopify_product_id: '20', shopify_variant_id: '201', shopify_product_name: 'Calça', sku: 'C1')
    @customer = @client.customers.create!(shopify_customer_id: '5', name: 'Ana', email: 'ana@example.com')
    @wishlist = @client.customer_wishlists.create!(shopify_customer_id: 5, product_ids: %w[10 20], created_at: 3.days.ago)
    @client.customer_wishlists.create!(shopify_customer_id: 6, product_ids: %w[10])
    @client.customer_wishlists.create!(shopify_customer_id: 7, product_ids: [])
    [%w[add 10 a], %w[add 10 b], %w[remove 10 b], %w[add 20 a]].each do |kind, id, visitor|
      @client.wishlist_events.create!(kind:, shopify_product_id: id, visitor_id: visitor, created_at: 1.day.ago)
    end
    order = Order.create!(client: @client, customer: @customer, shopify_order_id: "o#{SecureRandom.hex(3)}", shopify_creation_date: 1.day.ago)
    OrderItem.create!(order:, product: Product.find_by(shopify_variant_id: '201'), quantity: 1, sku: 'C1')
  end

  test 'números, produtos e clientes com o que compraram depois de favoritar' do
    report = Wishlists::Report.new(client: @client)
    assert_equal [3, 1, 2], [report.adds, report.removes, report.visitors]
    assert_equal [2, 3], [report.customers_with_items, report.saved_items]

    moletom, calca = report.products
    assert_equal ['Moletom', 2, 1, 2, 0], [moletom.name, moletom.adds, moletom.removes, moletom.saved, moletom.bought]
    assert_equal ['Calça', 1, 1], [calca.name, calca.saved, calca.bought]

    ana = report.customer_rows.find { |r| r.customer == @customer }
    assert_equal %w[20], ana.bought_ids
    assert_equal [6], report.customer_rows(only: 'nao_comprou').map { |r| r.wishlist.shopify_customer_id }
    assert_equal 3, report.daily.sum(&:last)
  end
end
