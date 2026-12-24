require 'test_helper'

class Shopify::OrdersTest < ActiveSupport::TestCase
  FakePage = Struct.new(:body, :next_page_info)
  FakeTokenResponse = Struct.new(:code, :parsed_response) do
    def success? = code == 200
  end
  FakeApi = Struct.new(:handler) do
    def get(**args) = FakePage.new(*handler.call(**args).values_at(:body, :next_page_info))
  end

  setup do
    # Shopify::Orders memoizes @location as a class-level ivar across calls (pre-existing
    # behavior, out of scope for this task). Reset it so each test resolves its own
    # Location instead of reusing one from a previous test's rolled-back transaction.
    Shopify::Orders.instance_variable_set(:@location, nil)
  end

  def build_client
    Client.create!(name: 'Loja Teste', email: "loja-#{SecureRandom.hex(4)}@example.com")
  end

  def shopify_order_payload(overrides = {})
    {
      'id' => 555_001,
      'name' => '#1001',
      'created_at' => '2026-03-10T12:00:00-03:00',
      'tags' => 'VendedoraElo, promo',
      'subtotal_price' => '200.00',
      'total_discounts' => '20.00',
      'total_price' => '180.00',
      'cancelled_at' => nil,
      'note_attributes' => [],
      'line_items' => [],
      'customer' => nil
    }.merge(overrides)
  end

  test 'persists tags, subtotal_price, total_discounts, total_price and cancelled_at' do
    client = build_client

    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload,
      session: nil,
      client: client
    )

    order.reload
    assert_equal 'VendedoraElo, promo', order.tags
    assert_equal 200.00, order.subtotal_price.to_f
    assert_equal 20.00, order.total_discounts.to_f
    assert_equal 180.00, order.total_price.to_f
    assert_nil order.cancelled_at
  end

  test 'persists cancelled_at when the Shopify order was cancelled' do
    client = build_client

    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload('id' => 555_002, 'cancelled_at' => '2026-03-11T09:00:00-03:00'),
      session: nil,
      client: client
    )

    assert order.reload.cancelled_at.present?
  end

  test 'pedido importado de outra plataforma fica com a data da compra, não a da importação' do
    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload('id' => 555_010, 'created_at' => '2026-12-24T02:00:00-03:00', 'processed_at' => '2023-05-31T21:01:52-03:00',
                            'cancelled_at' => '2026-12-24T02:00:05-03:00',
                            'fulfillments' => [{ 'created_at' => '2026-12-24T02:00:02-03:00' }]),
      session: nil, client: build_client
    ).reload

    purchase = Time.parse('2023-05-31T21:01:52-03:00')
    assert_equal [purchase] * 4, [order.shopify_creation_date, order.created_at, order.cancelled_at, order.fulfilled_at].map(&:to_time)
  end

  test 'pedido da própria loja continua com as datas da Shopify' do
    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload('id' => 555_011, 'processed_at' => '2026-03-10T11:59:58-03:00', 'cancelled_at' => '2026-03-11T09:00:00-03:00'),
      session: nil, client: build_client
    ).reload

    assert_equal [Time.parse('2026-03-10T12:00:00-03:00'), Time.parse('2026-03-11T09:00:00-03:00')],
                 [order.shopify_creation_date, order.cancelled_at].map(&:to_time)
  end

  test 'attributes the order to the landing page from the _landing_page note attribute' do
    client = build_client
    landing_page = client.landing_pages.create!(name: 'Drop', slug: 'drop-01', template: 'drop_01_1822')

    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload('id' => 555_003,
                            'note_attributes' => [{ 'name' => '_landing_page', 'value' => landing_page.id.to_s }]),
      session: nil,
      client: client
    )

    assert_equal landing_page.id, order.reload.landing_page_id
  end

  test 'ignores a _landing_page attribute that belongs to another client' do
    client = build_client
    other_page = build_client.landing_pages.create!(name: 'Outra', slug: 'outra', template: 'drop_01_1822')

    order = Shopify::Orders.create_or_update_order_from_shopify(
      shopify_order_payload('id' => 555_004,
                            'note_attributes' => [{ 'name' => '_landing_page', 'value' => other_page.id.to_s }]),
      session: nil,
      client: client
    )

    assert_nil order.reload.landing_page_id
  end

  test 'token que vence no meio da importação é trocado e a leitura segue até a última página' do
    client = build_client
    client.update_columns(shopify_shop_url: 'loja-teste.myshopify.com', shopify_access_token: 'velho',
                          shopify_refresh_token: 'shprt', shopify_api_key: 'key', shopify_api_secret: 'secret',
                          shopify_token_expires_at: 30.minutes.from_now)
    session = ShopifyAPI::Auth::Session.new(shop: client.shopify_shop_url, access_token: client.shopify_access_token)
    used = []

    api = lambda do |session:|
      token = session.access_token # como na gem: o token é copiado quando o client é criado
      get = lambda do |path:, query: nil, **|
        used << [path, token]
        if path != 'orders'
          { body: { 'customer' => { 'id' => 777_001, 'first_name' => 'Ana', 'email' => 'ana@example.com' } } }
        elsif query[:page_info]
          { body: { 'orders' => [shopify_order_payload('id' => 555_102, 'name' => '#1102')] } }
        else
          client.shopify_token_expires_at = 1.minute.from_now
          client.save!(validate: false)
          { body: { 'orders' => [shopify_order_payload('id' => 555_101, 'name' => '#1101',
                                                       'customer' => { 'id' => 777_001 })] }, next_page_info: 'p2' }
        end
      end
      FakeApi.new(get)
    end
    renewed = { 'access_token' => 'novo', 'refresh_token' => 'shprt2', 'expires_in' => 3600,
                'refresh_token_expires_in' => 7_776_000 }

    total = ShopifyAPI::Clients::Rest::Admin.stub(:new, api) do
      HTTParty.stub(:post, FakeTokenResponse.new(200, renewed)) do
        Shopify::Orders.sync_shopify_orders_to_rails(session:, client:)
      end
    end

    assert_equal 2, total
    assert_equal [%w[orders velho], ['customers/777001.json', 'novo'], %w[orders novo]], used
    assert_equal %w[#1101 #1102], Order.where(client_id: client.id).order(:shopify_order_id).pluck(:shopify_order_number)
  end
end
