require 'test_helper'

class Nuvemshop::ImporterTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Aylla Teste', email: "aylla-#{SecureRandom.hex(4)}@example.com")
    @importer = Nuvemshop::Importer.new(@client)
  end

  def order_payload(**overrides)
    {
      'id' => 871_254_203, 'number' => 1203, 'created_at' => '2026-12-01T13:00:00+0000',
      'updated_at' => '2026-12-01T13:05:00+0000', 'status' => 'open', 'payment_status' => 'paid',
      'subtotal' => '200.00', 'discount' => '20.00', 'total' => '195.00',
      'coupon' => [{ 'code' => 'BEMVINDA' }],
      'customer' => {
        'id' => 55_001, 'name' => 'Maria da Silva Souza', 'email' => 'maria@example.com',
        'phone' => '+5511999990000', 'total_spent' => '195.00', 'accepts_marketing' => true,
        'default_address' => { 'address' => 'Rua A', 'number' => '10', 'floor' => 'ap 2', 'locality' => 'Centro',
                               'city' => 'São Paulo', 'province' => 'São Paulo', 'zipcode' => '01000000', 'country' => 'BR' }
      },
      'products' => [{ 'sku' => 'VEST-P', 'price' => '100.00', 'quantity' => 2 }]
    }.merge(overrides)
  end

  test 'imports an order with its customer, items, coupon and shipping under prefixed ids' do
    order = @importer.import_order(order_payload)

    assert_equal 'nuvemshop-871254203', order.shopify_order_id
    assert_equal '#1203', order.shopify_order_number
    assert_equal @client.id, order.client_id
    assert_equal 195.0, order.total_price.to_f
    assert_equal 15.0, order.total_shipping_price.to_f
    assert_equal 'BEMVINDA', order.discount_code
    assert_nil order.cancelled_at
    assert_equal [['VEST-P', 2]], order.order_items.map { |i| [i.sku, i.quantity] }

    customer = order.customer
    assert_equal 'nuvemshop-55001', customer.shopify_customer_id
    assert_equal ['Maria', 'da Silva Souza'], [customer.first_name, customer.last_name]
    assert_equal 'subscribed', customer.email_marketing_state
    assert_equal 'Rua A, 10', customer.default_address_address1
    assert_equal @client.id, customer.client_id
  end

  test 'importing the same order again updates it instead of duplicating' do
    @importer.import_order(order_payload)
    @importer.import_order(order_payload('products' => [{ 'sku' => 'VEST-P', 'price' => '100.00', 'quantity' => 3 }]))

    assert_equal 1, Order.where(client_id: @client.id).count
    assert_equal 3, Order.find_by(client_id: @client.id).order_items.sole.quantity
  end

  test 'voided payments and cancelled orders get a cancellation date; abandoned ones are skipped' do
    assert @importer.import_order(order_payload('payment_status' => 'voided')).cancelled_at
    assert @importer.import_order(order_payload('id' => 2, 'status' => 'cancelled', 'cancelled_at' => '2026-12-02T10:00:00+0000')).cancelled_at
    assert_nil @importer.import_order(order_payload('id' => 3, 'payment_status' => 'abandoned'))
  end

  test 'imports one product row per variant with localized names and promotional price' do
    @importer.import_product(
      'id' => 900, 'name' => { 'pt' => 'Vestido Linho' }, 'tags' => 'verão', 'published' => true,
      'images' => [{ 'src' => 'https://cdn.example.com/v.jpg' }],
      'variants' => [
        { 'id' => 1, 'sku' => 'VEST-P', 'price' => '150.00', 'promotional_price' => '120.00', 'stock' => 4, 'values' => [{ 'pt' => 'P' }] },
        { 'id' => 2, 'sku' => 'VEST-M', 'price' => '150.00', 'promotional_price' => nil, 'stock' => nil, 'values' => [{ 'pt' => 'M' }] }
      ]
    )

    small = Product.find_by!(client_id: @client.id, shopify_variant_id: 'nuvemshop-1')
    assert_equal ['Vestido Linho', 'P', 120.0, 150.0, 4, true],
                 [small.shopify_product_name, small.option1, small.price.to_f, small.compare_at_price.to_f, small.inventory_quantity, small.inventory_tracked]

    medium = Product.find_by!(client_id: @client.id, shopify_variant_id: 'nuvemshop-2')
    assert_equal [150.0, nil, false], [medium.price.to_f, medium.compare_at_price, medium.inventory_tracked]
  end
end
