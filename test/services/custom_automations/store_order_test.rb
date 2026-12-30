require 'test_helper'

class CustomAutomations::StoreOrderTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  BELVEDERE = CustomAutomations::StoreOrderShopify::LOCATION_ID
  OTHER = 'gid://shopify/Location/1'.freeze
  Sales = Tiny::Sales

  # Uma conta do Tiny em memória. `log` guarda as escritas; `fail_after` faz a escrita valer e perde a resposta.
  class FakeTiny
    attr_reader :orders_by_id, :notes, :log, :saldo, :payloads
    attr_accessor :fail_after, :emit_to, :stock_on_emit, :methods_list

    def initialize(log, name)
      @log = log
      @name = name
      @orders_by_id = {}
      @notes = {}
      @saldo = { '50' => 5 }
      @payloads = []
      @emit_to = 6
      @methods_list = [{ 'id' => 77, 'nome' => 'Cartão de Crédito' }]
    end

    def orders(since:, cpfCnpj: nil) = orders_by_id.values # rubocop:disable Naming/MethodParameterName, Lint/UnusedMethodArgument
    def order(id) = orders_by_id.fetch(id.to_i)
    def invoice(id) = notes.fetch(id.to_i)
    def contacts(_cpf) = []
    def create_contact(_data) = { 'id' => 9 }
    def products_with_code(code) = code == 'A1' ? [{ 'id' => 49, 'sku' => 'A1', 'tipoVariacao' => 'P' }, { 'id' => 50, 'sku' => 'A1', 'tipoVariacao' => 'V' }] : []
    def balance(id) = saldo.fetch(id.to_s).to_d
    def payment_methods = methods_list

    def create_order(payload)
      payloads << payload
      id = 900 + payloads.size
      orders_by_id[id] = { 'id' => id, 'numeroPedido' => id, 'situacao' => 3, 'observacoesInternas' => payload[:observacoesInternas],
                           'valorTotalPedido' => payload[:itens].sum { |i| i[:quantidade] * i[:valorUnitario] } + payload[:valorFrete] - payload[:valorDesconto] }
      write(:create_order, { 'id' => id, 'numeroPedido' => id.to_s })
    end

    def generate_invoice(order_id)
      notes[70] = { 'id' => 70, 'numero' => '123', 'situacao' => 1, 'chaveAcesso' => 'CHAVE' }
      order(order_id)['idNotaFiscal'] = 70
      write(:generate_invoice, { 'id' => 70, 'numero' => 123 })
    end

    def emit_invoice(id)
      notes[id.to_i]['situacao'] = emit_to
      saldo['50'] -= 2 if stock_on_emit
      write(:emit_invoice)
    end

    def post_invoice_stock(_id)
      saldo['50'] -= 2
      write(:post_invoice_stock)
    end

    def set_situation(id, situation)
      order(id)['situacao'] = situation
      write(:"situation_#{situation}")
    end

    private

    def write(action, result = {})
      log << [@name, action]
      if fail_after == action
        self.fail_after = nil
        raise Sales::Unclear, 'O Tiny não respondeu'
      end
      result
    end
  end

  class FakeShopify
    attr_accessor :sales

    def initialize(sales) = @sales = sales
    def check_access! = nil
    def store_orders(since:) = sales.select(&:store?) # rubocop:disable Lint/UnusedMethodArgument
    def find(id) = sales.find { |s| s.id == id }
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @log = []
    @source = FakeTiny.new(@log, '03')
    @target = FakeTiny.new(@log, '02')
    @source.orders_by_id[10] = {
      'id' => 10, 'numeroPedido' => 7800, 'situacao' => 3, 'ecommerce' => { 'numeroPedidoEcommerce' => '1001' }, 'valor' => '190.00', 'data' => '2026-12-30',
      'cliente' => { 'nome' => 'Ana', 'cpfCnpj' => '123.456.789-09', 'endereco' => { 'endereco' => 'Rua A', 'numero' => '1' } },
      'enderecoEntrega' => { 'endereco' => 'Rua B', 'numero' => '22', 'telefone' => '31999' }, 'valorTotalPedido' => 190, 'valorDesconto' => 20, 'valorFrete' => 10,
      'pagamento' => { 'formaRecebimento' => { 'id' => 5, 'nome' => 'Cartão de crédito' }, 'parcelas' => [{ 'dias' => 30, 'valor' => 190, 'formaRecebimento' => { 'id' => 5, 'nome' => 'Cartão de crédito' } }] },
      'itens' => [{ 'produto' => { 'id' => 3, 'sku' => 'A1', 'descricao' => 'Blusa' }, 'quantidade' => 2, 'valorUnitario' => 100 }]
    }
    @sale = CustomAutomations::StoreOrderShopify::Order.new(id: 'gid://shopify/Order/555', name: '#1001', date: Date.current, paid: true, cancelled: false,
                                                            locations: [BELVEDERE], items: { 'A1' => 2 })
    @shopify = FakeShopify.new([@sale])
  end

  def enable! = CustomAutomationSetting.create!(client: @client, kind: 'tiny_store_orders', settings: { 'enabled' => true })
  def sync(**options) = CustomAutomations::StoreOrderSync.new(@client, source: @source, shopify: @shopify, **options).call
  def info = CustomAutomationSetting.find_by(client: @client, kind: 'tiny_store_orders').settings
  def actions = @log.map(&:last)

  def move(review: false)
    record = @client.tiny_store_orders.sole
    CustomAutomations::StoreOrder.start(record, review:) unless record.status == 'processing'
    CustomAutomations::StoreOrder.new(record.reload, source: @source, target: @target, shopify: @shopify).run
    record.reload
  end

  test 'nasce desligada; o clique só lista; ligada, põe na fila uma vez' do
    sync
    assert_equal 0, @client.tiny_store_orders.count
    assert_no_enqueued_jobs { sync(force: true) }
    assert_equal ['pending', '#1001', '7800'], @client.tiny_store_orders.sole.values_at(:status, :shopify_order_name, :source_order_number)

    CustomAutomationSetting.for(@client, 'tiny_store_orders').tap { |s| s.enabled = true }.save!
    assert_enqueued_jobs(1, only: CustomAutomations::StoreOrderJob) { 2.times { sync } }
  end

  test 'cria e emite na 02 antes de cancelar na 03; baixa o estoque e marca enviado' do
    sync(force: true)
    record = move
    assert_equal ['done', '901', '70', '123', 'CHAVE'], record.values_at(:status, :target_order_id, :note_id, :note_number, :access_key)
    assert_equal [['02', :create_order], ['02', :generate_invoice], ['02', :emit_invoice], ['03', :situation_2], ['02', :post_invoice_stock], ['02', :situation_5]], @log

    payload = @target.payloads.sole
    assert_equal [{ produto: { id: 50 }, quantidade: 2, valorUnitario: 100.0 }], payload[:itens]
    assert_equal [9, 20.0, 10.0], payload.values_at(:idContato, :valorDesconto, :valorFrete)
    assert_equal({ 'endereco' => 'Rua B', 'enderecoNro' => '22', 'fone' => '31999' }, payload[:enderecoEntrega])
    assert_equal({ 'id' => 77 }, payload[:pagamento]['parcelas'].sole['formaRecebimento'])
  end

  %i[create_order generate_invoice emit_invoice post_invoice_stock situation_5].each do |action|
    test "resposta perdida em #{action}: tenta de novo sem repetir pedido, nota nem estoque" do
      sync(force: true)
      @target.fail_after = action
      assert_equal 'retrying', move.status
      assert_equal 'done', move.status
      assert_equal 3, @target.saldo['50']
      %i[create_order generate_invoice emit_invoice post_invoice_stock situation_2].each { |a| assert_equal 1, actions.count(a), a }
    end
  end

  test 'resposta perdida ao cancelar na 03 também não repete' do
    sync(force: true)
    @source.fail_after = :situation_2
    assert_equal 'retrying', move.status
    assert_equal 'done', move.status
    assert_equal 1, actions.count(:situation_2)
  end

  test 'a rotina retoma o que ficou esperando o Tiny, mesmo desligada' do
    sync(force: true)
    @target.fail_after = :create_order
    record = move
    assert_no_enqueued_jobs { sync }
    record.update!(step_started_at: 6.minutes.ago)
    assert_enqueued_jobs(1, only: CustomAutomations::StoreOrderJob) { sync }
  end

  test 'conta que baixa o estoque ao emitir não baixa duas vezes' do
    @target.stock_on_emit = true
    sync(force: true)
    assert_equal 'done', move.status
    assert_not_includes actions, :post_invoice_stock
    assert_equal 3, @target.saldo['50']
  end

  test 'criar sem emitir para na nota pendente; venda da loja durante a conferência não esconde a baixa' do
    sync(force: true)
    assert_equal 'review', move(review: true).status
    assert_equal %i[create_order generate_invoice], actions
    @target.saldo['50'] = 3 # a loja vendeu 2
    assert_equal 'done', move.status
    assert_equal 1, @target.saldo['50']
  end

  test 'nota rejeitada não cancela a 03 e pode ser emitida de novo' do
    @target.emit_to = 5
    sync(force: true)
    record = move
    assert_equal 'error', record.status
    assert_match 'não foi autorizada', record.error_message
    assert_equal 3, @source.order(10)['situacao']

    @target.emit_to = 6
    assert_equal 'done', move.status
  end

  test 'para antes de criar se algo não bate' do
    { 'já foi faturado' => -> { @source.order(10)['idNotaFiscal'] = 44 }, 'não batem' => -> { @sale.items = { 'A1' => 1 } },
      'não está pago' => -> { @sale.paid = false }, 'só para a Belvedere' => -> { @sale.locations = [OTHER] },
      'Forma de recebimento' => -> { @target.methods_list = [] } }.each do |message, change|
      before = [@source.orders_by_id[10].deep_dup, @sale.dup, @target.methods_list]
      sync(force: true)
      change.call
      record = move
      assert_equal 'error', record.status
      assert_match message, record.error_message
      assert_empty @log
      @source.orders_by_id[10], @sale, @target.methods_list = before
      @shopify.sales = [@sale]
      record.destroy!
    end
  end

  test 'faturado na 03 depois de criado na 02: não emite outra nota' do
    sync(force: true)
    move(review: true)
    @source.order(10)['idNotaFiscal'] = 44
    assert_equal 'error', move.status
    assert_not_includes actions, :emit_invoice
  end

  test 'não pago espera, dois locais não passam, outro local fica fora' do
    enable!
    @sale.paid = false
    sync
    assert_equal 'waiting', @client.tiny_store_orders.sole.status
    @sale.locations = [BELVEDERE, OTHER]
    assert_no_enqueued_jobs { sync }
    assert_equal 'mixed', @client.tiny_store_orders.sole.status
    @sale.locations = [OTHER]
    sync
    assert_equal 0, @client.tiny_store_orders.count
  end

  test 'pedido importado de novo na 03 não passa outra vez e aparece no aviso; o que falta na 03 também' do
    enable!
    sync
    move
    @source.orders_by_id[11] = @source.order(10).merge('id' => 11, 'situacao' => 3)
    assert_no_enqueued_jobs { sync }
    assert_equal ['#1001'], info['reimported']

    @source.orders_by_id.clear
    sync
    assert_equal ['#1001'], info['missing_in_source']
  end

  test 'vendido e ainda sem baixa na 02 é reservado no estoque da Belvedere' do
    sync(force: true)
    assert_equal({ 'A1' => 2 }, TinyStoreOrder.reserved_quantities(@client))
    move
    assert_empty TinyStoreOrder.reserved_quantities(@client)
  end

  test 'Shopify: exige o escopo e soma os itens por SKU' do
    api = Object.new
    def api.query(graphql, variables: nil) # rubocop:disable Lint/UnusedMethodArgument
      return { 'currentAppInstallation' => { 'accessScopes' => [{ 'handle' => 'read_orders' }] } } if graphql.include?('accessScopes')

      line = { 'sku' => 'A1', 'totalQuantity' => 1 }
      { 'order' => { 'id' => 'gid://shopify/Order/5', 'name' => '#5', 'createdAt' => '2026-12-31T01:00:00Z', 'cancelledAt' => nil, 'displayFinancialStatus' => 'PAID',
                     'fulfillmentOrders' => { 'nodes' => [
                       { 'status' => 'OPEN', 'assignedLocation' => { 'location' => { 'id' => BELVEDERE } }, 'lineItems' => { 'nodes' => [line, line] } },
                       { 'status' => 'CANCELLED', 'assignedLocation' => { 'location' => { 'id' => OTHER } }, 'lineItems' => { 'nodes' => [line] } }
                     ] } } }
    end
    reader = CustomAutomations::StoreOrderShopify.new(@client, api:)
    assert_raises(CustomAutomations::StoreOrderShopify::Error) { reader.check_access! }
    order = reader.find('gid://shopify/Order/5')
    assert_equal [true, false, { 'A1' => 2 }, Date.new(2026, 12, 30), %w[5 #5]], [order.store?, order.mixed?, order.items, order.date, order.keys]
  end
end
