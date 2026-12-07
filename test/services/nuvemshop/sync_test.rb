require 'test_helper'

class Nuvemshop::SyncTest < ActiveSupport::TestCase
  class FakeApi
    attr_reader :posted

    def initialize(pages)
      @pages = pages
      @posted = []
    end

    def each_batch(path, _query = {})
      Array(@pages[path]).each { |batch| yield batch }
    end

    def get(path, _query = {})
      @pages[path]
    end

    def post(path, body)
      @posted << [path, body]
    end
  end

  setup do
    @client = Client.create!(name: 'Aylla Sync', email: "sync-#{SecureRandom.hex(4)}@example.com",
                             nuvemshop_store_id: "#{rand(10**8)}", nuvemshop_access_token: 'token')
  end

  test 'run imports every resource and stamps the sync time' do
    api = FakeApi.new(
      'products' => [[{ 'id' => 1, 'name' => { 'pt' => 'Saia' }, 'variants' => [{ 'id' => 11, 'sku' => 'SAIA', 'price' => '90.00' }] }]],
      'customers' => [[{ 'id' => 7, 'name' => 'Ana', 'email' => 'ana@example.com' }]],
      'orders' => [[{ 'id' => 70, 'number' => 100, 'payment_status' => 'paid', 'subtotal' => '90.00', 'discount' => '0',
                      'total' => '90.00', 'customer' => { 'id' => 7, 'name' => 'Ana' }, 'products' => [{ 'sku' => 'SAIA', 'price' => '90.00', 'quantity' => 1 }] }]]
    )

    result = Nuvemshop::Sync.new(@client, api:).run

    assert_equal({ products: 1, customers: 1, orders: 1 }, result)
    assert @client.reload.nuvemshop_synced_at
    order = Order.find_by!(client_id: @client.id, shopify_order_id: 'nuvemshop-70')
    assert_equal Product.find_by!(client_id: @client.id, sku: 'SAIA').id, order.order_items.sole.product_id
  end

  test 'register_webhooks creates only the events missing for our url' do
    url = 'https://www.mewtda.com.br/webhooks/nuvemshop'
    api = FakeApi.new('webhooks' => [{ 'event' => 'order/created', 'url' => url }, { 'event' => 'order/paid', 'url' => 'https://outro.app/hook' }])

    Nuvemshop::Sync.new(@client, api:).register_webhooks(url)

    events = api.posted.map { |_, body| body[:event] }
    assert_not_includes events, 'order/created'
    assert_includes events, 'order/paid'
    assert_equal Nuvemshop::Sync::WEBHOOK_EVENTS.size - 1, events.size
  end
end
