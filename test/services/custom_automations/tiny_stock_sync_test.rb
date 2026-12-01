require 'test_helper'

class CustomAutomations::TinyStockSyncTest < ActiveSupport::TestCase
  NOW = Time.find_zone('America/Sao_Paulo').local(2026, 12, 1, 10)
  DEPOSIT = 'Fullfillment Log+'.freeze

  class FakeShopify
    def initialize(nodes) = @nodes = nodes

    def query(_graphql)
      { 'productVariants' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => @nodes } }
    end
  end

  class FakeTiny
    attr_reader :updates, :changes_since
    attr_accessor :changes, :fail_ids

    def initialize(products)
      @products = products
      @changes = []
      @updates = []
      @fail_ids = []
    end

    def products_page(_page) = [@products, 1]

    def stock_changes_page(since, _page)
      @changes_since = since
      [@changes, @changes.any? ? 1 : 0]
    end

    def set_stock(id, quantity, deposit:, note: nil)
      raise CustomAutomations::TinyApi::Error, 'Produto bloqueado' if @fail_ids.include?(id)

      @updates << [id, quantity, deposit]
      { 'status' => 'OK' }
    end
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "ff-#{SecureRandom.hex(4)}@example.com")
    @tiny = FakeTiny.new([
                           tiny_product('1', 'A1', 'V'), tiny_product('2', 'B2', 'V'), tiny_product('9', 'PAI', 'P'),
                           tiny_product('3', 'DUP', 'V'), tiny_product('4', 'DUP', 'N'), tiny_product('5', 'C3', 'N')
                         ])
    CustomAutomationSetting.create!(client: @client, kind: 'tiny_stock_sync', settings: { 'enabled' => true })
  end

  def tiny_product(id, code, kind) = { 'id' => id, 'codigo' => code, 'tipoVariacao' => kind }

  def variant(sku, quantity, tracked: true)
    { 'sku' => sku, 'inventoryQuantity' => quantity, 'inventoryItem' => { 'tracked' => tracked } }
  end

  def sync(nodes, now: NOW, force: false)
    CustomAutomations::TinyStockSync.new(@client, token_env: 'X', deposit: DEPOSIT, now:, force:, tiny: @tiny,
                                                  shopify: FakeShopify.new(nodes))
  end

  def setting = CustomAutomationSetting.find_by(client: @client, kind: 'tiny_stock_sync')

  test 'starts turned off: only runs when switched on or run by hand' do
    setting.update!(settings: {})

    assert_nil sync([variant('A1', 5)]).call
    assert_empty @tiny.updates

    sync([variant('A1', 5)], force: true).call
    assert_equal [['1', 5, DEPOSIT]], @tiny.updates
    assert_not setting.reload.enabled?(default: false)
  end

  test 'first run pushes every Shopify SKU that exists in Tiny as a balance in the deposit' do
    nodes = [variant('A1', 5), variant('B2', -2), variant('DUP', 1), variant('PAI', 3), variant('X9', 4),
             variant('C3', 7, tracked: false), variant('', 1)]

    result = sync(nodes).call

    assert_equal [['1', 5, DEPOSIT], ['2', 0, DEPOSIT]], @tiny.updates
    assert_equal 2, result['matched']
    assert_equal %w[DUP PAI X9], result['missing_in_tiny']
    assert_equal %w[DUP], result['duplicated_skus']
    assert_equal 0, result['remaining']
    assert_equal({ 'A1' => 5, 'B2' => 0 }, setting.settings['tiny_stock'])
    assert_nil setting.settings['running_since']
  end

  test 'next run only pushes what differs, including changes made on the Tiny side' do
    sync([variant('A1', 5), variant('B2', 2)]).call
    @tiny.updates.clear
    @tiny.changes = [{ 'id' => '2', 'codigo' => 'B2', 'depositos' => [
      { 'deposito' => { 'nome' => 'Defeito/perda', 'saldo' => 9 } },
      { 'deposito' => { 'nome' => DEPOSIT, 'saldo' => 1 } }
    ] }]

    sync([variant('A1', 4), variant('B2', 2)], now: NOW + 10.minutes).call

    assert_equal [['1', 4, DEPOSIT], ['2', 2, DEPOSIT]], @tiny.updates
    assert_equal NOW - 5.minutes, @tiny.changes_since
  end

  test 'caps balances per run and leaves the rest for the next one' do
    stub_const(:MAX_UPDATES_PER_RUN, 1) do
      result = sync([variant('A1', 5), variant('B2', 2)]).call
      assert_equal 1, result['remaining']

      sync([variant('A1', 5), variant('B2', 2)], now: NOW + 10.minutes).call
    end

    assert_equal %w[1 2], @tiny.updates.map(&:first)
  end

  test 'keeps going when Tiny rejects one product and retries it next run' do
    @tiny.fail_ids = ['1']

    result = sync([variant('A1', 5), variant('B2', 2)]).call

    assert_equal [{ 'sku' => 'A1', 'error' => 'Produto bloqueado' }], result['failed']
    assert_equal [['2', 2, DEPOSIT]], @tiny.updates
    assert_not setting.settings['tiny_stock'].key?('A1')
  end

  test 'skips the run while another one is in progress' do
    setting.update!(settings: { 'enabled' => true, 'running_since' => 5.minutes.ago.iso8601 })

    assert_nil sync([variant('A1', 5)]).call
    assert_empty @tiny.updates
  end

  test 'records the error and releases the lock when the run fails' do
    shopify = Object.new
    shopify.define_singleton_method(:query) { |_| raise StandardError, 'Shopify fora' }
    service = CustomAutomations::TinyStockSync.new(@client, token_env: 'X', deposit: DEPOSIT, now: NOW,
                                                            tiny: @tiny, shopify:)

    assert_raises(StandardError) { service.call }
    assert_equal 'Shopify fora', setting.settings['last_error']
    assert_nil setting.settings['running_since']
  end

  private

  def stub_const(name, value)
    klass = CustomAutomations::TinyStockSync
    old = klass.const_get(name)
    klass.send(:remove_const, name)
    klass.const_set(name, value)
    yield
  ensure
    klass.send(:remove_const, name)
    klass.const_set(name, old)
  end
end
