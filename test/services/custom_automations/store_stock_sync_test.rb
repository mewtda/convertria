require 'test_helper'

class CustomAutomations::StoreStockSyncTest < ActiveSupport::TestCase
  NOW = Time.find_zone('America/Sao_Paulo').local(2026, 12, 16, 10)
  LOCATION = 'gid://shopify/Location/111351529781'.freeze

  class FakeShopify
    attr_reader :sets, :activations, :queried_locations
    attr_accessor :nodes, :errors

    def initialize(nodes)
      @nodes = nodes
      @sets = []
      @activations = []
      @queried_locations = []
      @errors = []
    end

    def query(graphql, variables: nil)
      if graphql.include?('inventorySetQuantities')
        input = variables[:input]
        raise 'name' unless input[:name] == 'available'
        raise 'legacy compare' if input.key?(:ignoreCompareQuantity)
        raise 'compare' unless input[:quantities].all? { |q| q.key?(:changeFromQuantity) && q[:changeFromQuantity].nil? }
        raise 'idempotent' unless graphql.include?('@idempotent(key: $key)') && variables[:key].present?

        @sets.concat(input[:quantities].map { |q| [q[:inventoryItemId], q[:locationId], q[:quantity]] })
        { 'inventorySetQuantities' => { 'userErrors' => @errors } }
      elsif graphql.include?('inventoryActivate')
        raise 'idempotent' unless graphql.include?('@idempotent(key: $key)') && variables[:key].present?

        @activations << [variables[:item], variables[:location], variables[:available]]
        { 'inventoryActivate' => { 'userErrors' => [] } }
      else
        @queried_locations << variables[:location]
        { 'productVariants' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => @nodes } }
      end
    end
  end

  class FakeTiny
    attr_accessor :rows, :product_calls

    def initialize(products, rows)
      @products = products
      @rows = rows
      @product_calls = 0
    end

    def products
      @product_calls += 1
      @products
    end

    def balances = @rows
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "ff-#{SecureRandom.hex(4)}@example.com")
    @tiny = FakeTiny.new([{ 'id' => 9, 'sku' => 'A1', 'tipoVariacao' => 'P' }, { 'id' => 1, 'sku' => 'A1', 'tipoVariacao' => 'V' }],
                         [row(9, 'A1', 0), row(1, 'A1', 5), row(2, 'B2', 3), row(3, 'C3', 7), row(4, 'NEG', -2),
                          row(5, 'DUP', 1), row(6, 'DUP', 2), row(7, 'NEG2', 0)])
    CustomAutomationSetting.create!(client: @client, kind: 'tiny_store_stock_sync', settings: { 'enabled' => true })
  end

  def row(id, sku, saldo) = { 'idProduto' => id, 'sku' => sku, 'saldo' => saldo, 'depositos' => [] }

  def variant(sku, available, tracked: true)
    level = available.nil? ? nil : { 'quantities' => [{ 'quantity' => available }] }
    { 'sku' => sku, 'inventoryItem' => { 'id' => "item-#{sku}", 'tracked' => tracked, 'inventoryLevel' => level } }
  end

  def sync(shopify, now: NOW, force: false)
    CustomAutomations::StoreStockSync.new(@client, account_cnpj: '20203489000297', location_id: '111351529781', now:, force:,
                                                   tiny: @tiny, shopify:)
  end

  def setting = CustomAutomationSetting.find_by(client: @client, kind: 'tiny_store_stock_sync')

  test 'starts turned off: only runs when switched on or run by hand' do
    setting.update!(settings: {})
    shopify = FakeShopify.new([variant('A1', 0)])

    assert_nil sync(shopify).call
    assert_empty shopify.sets

    sync(shopify, force: true).call
    assert_equal [['item-A1', LOCATION, 5]], shopify.sets
  end

  test 'first run sets the Belvedere stock to the exact Tiny balance of each SKU' do
    shopify = FakeShopify.new([variant('A1', 2), variant('B2', 3), variant('C3', nil), variant('NEG', 4),
                               variant('DUP', 1), variant('PAI', 1), variant('X9', 8), variant('UNT', 1, tracked: false),
                               variant('NEG2', nil)])

    result = sync(shopify).call

    assert_equal [LOCATION], shopify.queried_locations
    # B2 já está igual: não manda. Negativo no Tiny vira zero.
    assert_equal [['item-A1', LOCATION, 5], ['item-NEG', LOCATION, 0]], shopify.sets
    # C3 ainda não está no local: entra já com o saldo. NEG2, fora do local e com zero, fica de fora.
    assert_equal [['item-C3', LOCATION, 7]], shopify.activations
    assert_equal 3, result['updated_count']
    # O pai com o mesmo código de A1 fica de fora: vale o saldo da variação.
    assert_equal %w[DUP PAI X9], result['missing_in_tiny']
    assert_equal ['DUP'], result['duplicated_skus']
  end

  test 'later runs read the whole Tiny stock, send only what differs and reuse the parent list for a day' do
    sync(FakeShopify.new([variant('A1', 0), variant('B2', 0)])).call
    shopify = FakeShopify.new([variant('A1', 5), variant('B2', 3)])
    @tiny.rows = [row(9, 'A1', 0), row(1, 'A1', 8), row(2, 'B2', 3)]

    sync(shopify, now: NOW + 10.minutes).call

    assert_equal 1, @tiny.product_calls
    assert_equal [['item-A1', LOCATION, 8]], shopify.sets

    sync(FakeShopify.new([]), now: NOW + 25.hours).call
    assert_equal 2, @tiny.product_calls
  end

  test 'a sale made outside Tiny is undone: Tiny is the source of truth for the location' do
    sync(FakeShopify.new([variant('A1', 5)])).call
    shopify = FakeShopify.new([variant('A1', 4)])

    sync(shopify, now: NOW + 10.minutes).call

    assert_equal [['item-A1', LOCATION, 5]], shopify.sets
  end

  test 'Shopify errors are listed per SKU and the run still finishes' do
    shopify = FakeShopify.new([variant('A1', 0)])
    shopify.errors = [{ 'field' => ['input'], 'message' => 'Access denied' }]

    result = sync(shopify).call

    assert_equal 0, result['updated_count']
    assert_equal [{ 'sku' => 'A1', 'error' => 'Shopify: Access denied' }], result['failed']
  end

  test 'without the v3 connection of the 02 the error is saved' do
    TinyAccount.create!(client: @client, name: '02 - Loja Física', cnpj: '20203489000297')
    routine = CustomAutomations::StoreStockSync.new(@client, account_cnpj: '20203489000297', location_id: '1', now: NOW,
                                                             shopify: FakeShopify.new([]))

    assert_raises(CustomAutomations::StoreStockSync::Error) { routine.call }
    assert_match 'API v3', setting.reload.settings['last_error']
  end

  test 'without the 02 account in Tiny accounts the error is saved' do
    routine = CustomAutomations::StoreStockSync.new(@client, account_cnpj: '20203489000297', location_id: '1', now: NOW,
                                                             shopify: FakeShopify.new([]))

    assert_raises(CustomAutomations::StoreStockSync::Error) { routine.call }
    assert_match '20203489000297', setting.reload.settings['last_error']
    assert_nil setting.settings['running_since']
  end
end
