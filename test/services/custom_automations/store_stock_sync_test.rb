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
        raise 'compare' unless input[:ignoreCompareQuantity] && input[:name] == 'available'

        @sets.concat(input[:quantities].map { |q| [q[:inventoryItemId], q[:locationId], q[:quantity]] })
        { 'inventorySetQuantities' => { 'userErrors' => @errors } }
      elsif graphql.include?('inventoryActivate')
        @activations << [variables[:item], variables[:location], variables[:available]]
        { 'inventoryActivate' => { 'userErrors' => [] } }
      else
        @queried_locations << variables[:location]
        { 'productVariants' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => @nodes } }
      end
    end
  end

  class FakeTiny
    attr_reader :stock_calls
    attr_accessor :changes, :balances

    def initialize(products, balances)
      @products = products
      @balances = balances
      @changes = []
      @stock_calls = []
    end

    def products_page(_page) = [@products, 1]
    def stock_changes_page(_since, _page) = [@changes, @changes.any? ? 1 : 0]

    def stock(id)
      @stock_calls << id
      { 'id' => id, 'saldo' => @balances.fetch(id).to_s }
    end
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "ff-#{SecureRandom.hex(4)}@example.com")
    @tiny = FakeTiny.new([tiny_product('1', 'A1', 'V'), tiny_product('2', 'B2', 'V'), tiny_product('3', 'C3', 'N'),
                          tiny_product('4', 'NEG', 'N'), tiny_product('9', 'PAI', 'P'),
                          tiny_product('5', 'DUP', 'V'), tiny_product('6', 'DUP', 'N')],
                         { '1' => 5, '2' => 3, '3' => 7, '4' => -2 })
    CustomAutomationSetting.create!(client: @client, kind: 'tiny_store_stock_sync', settings: { 'enabled' => true })
  end

  def tiny_product(id, code, kind) = { 'id' => id, 'codigo' => code, 'tipoVariacao' => kind }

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
                               variant('DUP', 1), variant('PAI', 1), variant('X9', 8), variant('UNT', 1, tracked: false)])

    result = sync(shopify).call

    assert_equal [LOCATION], shopify.queried_locations
    assert_equal %w[1 2 3 4], @tiny.stock_calls.sort
    # B2 já está igual: não manda. Negativo no Tiny vira zero.
    assert_equal [['item-A1', LOCATION, 5], ['item-NEG', LOCATION, 0]], shopify.sets
    # C3 ainda não está no local: entra já com o saldo.
    assert_equal [['item-C3', LOCATION, 7]], shopify.activations
    assert_equal 3, result['updated_count']
    assert_equal %w[DUP PAI X9], result['missing_in_tiny']
    assert_equal ['DUP'], result['duplicated_skus']
    assert_equal 0, result['remaining']
  end

  test 'later runs only read what changed in Tiny and only send what differs' do
    shopify = FakeShopify.new([variant('A1', 0), variant('B2', 0)])
    sync(shopify).call
    shopify = FakeShopify.new([variant('A1', 5), variant('B2', 3)])
    @tiny.stock_calls.clear
    @tiny.changes = [{ 'id' => '1', 'codigo' => 'A1', 'saldo' => '8' }]

    sync(shopify, now: NOW + 10.minutes).call

    assert_empty @tiny.stock_calls
    assert_equal [['item-A1', LOCATION, 8]], shopify.sets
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

  test 'without the 02 account in Tiny accounts the error is saved' do
    routine = CustomAutomations::StoreStockSync.new(@client, account_cnpj: '20203489000297', location_id: '1', now: NOW,
                                                             shopify: FakeShopify.new([]))

    assert_raises(CustomAutomations::StoreStockSync::Error) { routine.call }
    assert_match '20203489000297', setting.reload.settings['last_error']
    assert_nil setting.settings['running_since']
  end
end
