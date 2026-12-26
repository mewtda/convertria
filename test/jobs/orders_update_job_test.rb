require 'test_helper'

class OrdersUpdateJobTest < ActiveSupport::TestCase
  # A API da Shopify respondendo com o status pedido; guarda os caminhos consultados.
  class FakeAdmin
    attr_reader :paths

    def initialize(code)
      @code = code
      @paths = []
    end

    def get(path:, **)
      @paths << path
      response = ShopifyAPI::Clients::HttpResponse.new(code: @code, headers: {}, body: { 'errors' => 'erro' })
      raise ShopifyAPI::Errors::HttpResponseError.new(response:)
    end
  end

  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com",
                             shopify_shop_url: 'loja.myshopify.com', shopify_access_token: 'token')
    @order = Order.create!(client: @client, shopify_order_id: "9#{SecureRandom.random_number(10**9)}")
  end

  def run_twice(code)
    api = FakeAdmin.new(code)
    ShopifyAPI::Clients::Rest::Admin.stub(:new, ->(**) { api }) do
      2.times { OrdersUpdateJob.perform_now(action: 'sync_customers_from_orders', client_id: @client.id) }
    end
    api.paths
  end

  test 'order deleted on Shopify is looked up only once' do
    assert_equal ["orders/#{@order.shopify_order_id}.json"], run_twice(404)
    assert_not_nil @order.reload.shopify_missing_at
  end

  test 'other Shopify failures are tried again in the next run' do
    assert_equal 2, run_twice(503).size
    assert_nil @order.reload.shopify_missing_at
  end
end
