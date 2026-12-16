require 'test_helper'

class CustomAutomations::BranchOrderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Tiny de uma empresa: pedidos de venda (de quem vende) e cadastro de produtos e contatos (de quem compra).
  class FakeTiny
    attr_accessor :orders, :products, :contacts, :detail_calls

    def initialize
      @orders = []
      @products = {}
      @contacts = {}
      @detail_calls = 0
    end

    def sales_orders_page(cnpj, _since, _page) = [orders.select { |o| o[:cnpj] == cnpj }.map { |o| o[:row] }, 1]

    def sales_order(id)
      @detail_calls += 1
      orders.find { |o| o[:row]['id'] == id }[:detail]
    end

    def find_contact_id(cnpj) = contacts[cnpj]
    def products_with_code(code) = [(products[code] && { 'id' => products[code], 'codigo' => code, 'tipoVariacao' => 'V' })].compact
  end

  class FakePurchaseOrders
    attr_reader :created
    attr_accessor :failure

    def initialize = @created = []

    def create(payload)
      raise failure if failure

      @created << payload
      { 'id' => 900 + @created.size, 'numeroPedido' => "OC#{@created.size}" }
    end
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @matriz = @client.tiny_accounts.create!(name: '01 - Matriz', cnpj: '20203489000106', refresh_token: 'r')
    @ecommerce = @client.tiny_accounts.create!(name: '03 - E-commerce', cnpj: '20203489000378')
    @seller = FakeTiny.new
    @buyer = FakeTiny.new
    @buyer.contacts['20203489000378'] = '761274373'
    @buyer.products['25201511002621'] = '920917677'
    @po = FakePurchaseOrders.new
    order(situacao: 'Em aberto')
  end

  def order(situacao:)
    row = { 'id' => '376673884', 'numero' => '7735', 'data_pedido' => '16/12/2026', 'situacao' => situacao }
    detail = row.merge('total_pedido' => '1280.00', 'cliente' => { 'cpf_cnpj' => '20.203.489/0001-06' },
                       'itens' => [{ 'item' => { 'codigo' => '25201511002621', 'descricao' => 'Blusa em Chiffon', 'quantidade' => '1.000', 'valor_unitario' => '1280.00' } }])
    @seller.orders = [{ cnpj: '20203489000106', row:, detail: }]
  end

  def sync = CustomAutomations::BranchOrder::Sync.new(@client, apis: { '20203489000378' => @seller, '20203489000106' => FakeTiny.new }).call

  def perform(record) = CustomAutomations::BranchOrder.new(record, buyer_api: @buyer, purchase_orders: @po).run.then { record.reload }

  test 'pedido em aberto só aparece; enviado gera a ordem de compra na 01 com os mesmos itens, uma vez só' do
    sync
    record = @client.tiny_branch_orders.sole
    assert_equal ['waiting', '7735', 'Em aberto', '03 - E-commerce → 01 - Matriz'], [record.status, record.sales_order_number, record.sales_status, record.route]
    assert_equal 1280, record.total

    order(situacao: 'Enviado')
    assert_enqueued_jobs(1, only: CustomAutomations::BranchOrderJob) { sync }
    record.reload
    assert_equal 'creating', record.status
    perform(record)
    assert_equal ['created', '901', 'OC1'], record.values_at(:status, :purchase_order_id, :purchase_order_number)
    payload = @po.created.sole
    assert_equal({ id: 761_274_373 }, payload[:contato])
    assert_equal [{ produto: { id: 920_917_677 }, quantidade: 1.0, valor: 1280.0 }], payload[:itens]
    assert_match 'Pedido de venda 7735 de 03 - E-commerce', payload[:observacoes]

    assert_no_enqueued_jobs { sync }
    assert_raises(CustomAutomations::BranchOrder::Error) { CustomAutomations::BranchOrder.start(record) }
  end

  test 'produto ou fornecedor faltando vira erro com o que falta; tentar de novo gera' do
    order(situacao: 'Enviado')
    @buyer.products.clear
    sync
    record = perform(@client.tiny_branch_orders.sole)
    assert_equal 'error', record.status
    assert_match '25201511002621: sem produto com este código em 01 - Matriz', record.error_message
    assert_empty @po.created

    @buyer.products['25201511002621'] = '920917677'
    CustomAutomations::BranchOrder.start(record)
    assert_equal 'created', perform(record).status
  end

  test 'sem resposta do Tiny pede conferência; "não foi gerada" gera de novo e "já foi" conclui' do
    order(situacao: 'Enviado')
    sync
    @po.failure = Tiny::PurchaseOrders::Unclear.new('O Tiny não respondeu à criação da ordem de compra')
    record = perform(@client.tiny_branch_orders.sole)
    assert_equal 'check_creating', record.status
    assert_raises(CustomAutomations::BranchOrder::Error) { CustomAutomations::BranchOrder.start(record) }

    CustomAutomations::BranchOrder.resolve(record, true, '555')
    assert_equal %w[created 555], record.reload.values_at(:status, :purchase_order_id)
  end

  test 'rotina desligada não lê nada; ignorado não gera' do
    CustomAutomationSetting.for(@client, CustomAutomations::BranchOrder::KIND).tap { |s| s.enabled = false }.save!
    sync
    assert_empty @client.tiny_branch_orders

    CustomAutomations::BranchOrder::Sync.new(@client, apis: { '20203489000378' => @seller, '20203489000106' => FakeTiny.new }, force: true).call
    record = @client.tiny_branch_orders.sole
    CustomAutomations::BranchOrder.toggle_ignore(record)
    order(situacao: 'Enviado')
    assert_no_enqueued_jobs { CustomAutomations::BranchOrder::Sync.new(@client, apis: { '20203489000378' => @seller, '20203489000106' => FakeTiny.new }, force: true).call }
    assert_equal 'ignored', record.reload.status
  end

  test 'aviso do Tiny (webhook) gera na hora só o pedido enviado para outra empresa' do
    order(situacao: 'Enviado')
    apis = { '20203489000378' => @seller }
    assert_enqueued_jobs(1, only: CustomAutomations::BranchOrderJob) do
      CustomAutomations::BranchOrder::Sync.new(@client, apis:).sync_orders(@ecommerce, ['376673884'])
    end
    assert_equal %w[creating 7735], @client.tiny_branch_orders.sole.values_at(:status, :sales_order_number)

    @seller.orders.first[:detail] = @seller.orders.first[:detail].merge('id' => '1', 'cliente' => { 'cpf_cnpj' => '111.222.333-44' })
    @seller.orders.first[:row]['id'] = '1'
    assert_no_enqueued_jobs { CustomAutomations::BranchOrder::Sync.new(@client, apis:).sync_orders(@ecommerce, ['1']) }
    assert_equal 1, @client.tiny_branch_orders.count, 'venda para consumidor não entra'
  end
end
