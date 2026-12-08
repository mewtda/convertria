require 'test_helper'
require_relative 'fake_api'

class PreSale::ProcessOrderTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    @api = PreSale::FakeApi.new({})
    @config = @client.pre_sale_variants.create!(shopify_product_id: 10, shopify_variant_id: 101, quantity: 3, arrives_on: Date.current + 10,
                                                variant_title: 'P')
  end

  def order(items, id: 900, cancelled_at: nil)
    PreSale::OrderPayload.from_rest(
      'id' => id, 'name' => '#1001', 'created_at' => Time.current.iso8601, 'cancelled_at' => cancelled_at&.iso8601,
      'email' => 'ana@example.com', 'customer' => { 'id' => 5, 'first_name' => 'Ana', 'last_name' => 'Lima', 'phone' => '+5511999999999' },
      'line_items' => items
    )
  end

  def line(id, variant_id, quantity: 1, properties: [])
    { 'id' => id, 'variant_id' => variant_id, 'quantity' => quantity, 'title' => 'Vestido', 'variant_title' => 'P', 'properties' => properties }
  end

  test 'records pre-sale items, tags the order and counts what was sold' do
    created = PreSale::ProcessOrder.call(@client, order([line(1, 101, quantity: 2, properties: [{ 'name' => 'Pré-venda', 'value' => 'chega em …' }]),
                                                        line(2, 555)]), api: @api)

    assert_equal 1, created.size
    item = created.first
    assert_equal ['Ana Lima', 'ana@example.com', 900, 2, @config.arrives_on], [item.customer_name, item.customer_email, item.shopify_order_id, item.quantity, item.arrives_on]
    assert_equal [[900, 'pré-venda']], @api.tags
    assert_equal 2, @config.reload.sold
    assert_equal true, @api.metafields[101][:ativa]
  end

  test 'an item of a variant in active pre-sale counts even without the property; running twice does not duplicate' do
    2.times { PreSale::ProcessOrder.call(@client, order([line(1, 101, quantity: 3)]), api: @api) }

    assert_equal 1, @client.pre_sale_order_items.count
    assert_equal 3, @config.reload.sold
    assert_equal false, @api.metafields[101][:ativa], 'esgotou: o tema deixa de mostrar'
  end

  test 'orders without pre-sale items are left alone' do
    @config.update!(arrives_on: Date.current - 1)

    assert_empty PreSale::ProcessOrder.call(@client, order([line(1, 101), line(2, 555)]), api: @api)
    assert_empty @api.tags
  end

  test 'a cancelled order gives the units back' do
    PreSale::ProcessOrder.call(@client, order([line(1, 101, quantity: 3)]), api: @api)
    PreSale::ProcessOrder.call(@client, order([line(1, 101, quantity: 3)], cancelled_at: Time.current), api: @api)

    assert_equal 0, @config.reload.sold
    assert_equal true, @api.metafields[101][:ativa]
    assert @client.pre_sale_order_items.first.cancelled_at
  end
end
