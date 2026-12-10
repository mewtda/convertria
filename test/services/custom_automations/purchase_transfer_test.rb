require 'test_helper'

class CustomAutomations::PurchaseTransferTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  SOURCE = '20203489000106'.freeze
  TARGET = '20203489000378'.freeze

  class FakeTiny
    attr_reader :calls
    attr_accessor :failures, :xml, :missing

    def initialize(cnpj)
      @cnpj = cnpj
      @calls = []
      @failures = {}
    end

    def hit(name, *args)
      @calls << [name, *args]
      raise @failures[name] if @failures[name]
    end

    def account_info = { 'cnpj_cpf' => @cnpj, 'razao_social' => 'FF', 'estado' => 'MG' }
    def product(_id) = { 'codigo' => 'SKU1' }
    def find_product_by_code(_code) = missing ? nil : { 'codigo' => 'SKU1', 'nome' => 'Vestido', 'ncm' => '6204', 'unidade' => 'UN', 'origem' => '0', 'id' => '77' }
    def stock(_id) = { 'saldo' => 5, 'saldoReservado' => 0, 'depositos' => [{ 'deposito' => { 'nome' => 'Fullfillment Log+', 'saldo' => 5 } }] }
    def invoice_xml(_id) = xml
    def create_invoice(payload) = hit(:create, payload) || { 'id' => '10', 'numero' => '55' }
    def emit_invoice(id) = hit(:emit, id)
    def import_supplier_xml(xml) = hit(:import, xml) || '20'
    def post_invoice_stock(id) = hit(:post, id)
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @transfer = @client.tiny_transfers.create!(tiny_order_id: '1', order_number: '9', order_date: Date.new(2026, 12, 2),
                                                lines: [{ 'sku' => 'SKU1', 'quantity' => '4.0', 'unit_value' => '50.5' }])
    @source = FakeTiny.new(SOURCE)
    @target = FakeTiny.new(TARGET)
    @source.xml = xml
    @natureza = ENV.fetch(CustomAutomations::FernandaFarahTransferNote::NATUREZA_ID_ENV, nil)
    ENV[CustomAutomations::FernandaFarahTransferNote::NATUREZA_ID_ENV] = '4242'
  end

  teardown { ENV[CustomAutomations::FernandaFarahTransferNote::NATUREZA_ID_ENV] = @natureza }

  def xml(status: '100', dest: TARGET)
    "<nfeProc xmlns=\"http://www.portalfiscal.inf.br/nfe\"><NFe><infNFe><emit><CNPJ>#{SOURCE}</CNPJ></emit><dest><CNPJ>#{dest}</CNPJ></dest></infNFe></NFe>" \
      "<protNFe><infProt><cStat>#{status}</cStat></infProt></protNFe></nfeProc>"
  end

  def service
    shopify = Object.new
    shopify.define_singleton_method(:query) { |_q| { 'productVariants' => { 'nodes' => [{ 'sku' => 'SKU1', 'inventoryQuantity' => 5 }] } } }
    CustomAutomations::PurchaseTransfer.new(@transfer, source: @source, target: @target, orders: @orders, shopify:, notes: @target)
  end

  def step(name)
    assert @transfer.claim!(name), "não começou #{name} em #{@transfer.status}"
    service.run(name)
    @transfer.reload
  end

  test 'gera, emite, dá entrada e lança o estoque' do
    step('create_note')
    assert_equal ['created', '10', 202], @transfer.values_at(:status, :out_note_id, :note_total)
    item = @source.calls.first[1].dig('nota_fiscal', 'itens', 0, 'item')
    assert_equal %w[SKU1 4 50.5], item.values_at('codigo', 'quantidade', 'valor_unitario')
    assert_equal '4242', @source.calls.first[1].dig('nota_fiscal', 'id_natureza_operacao')

    step('emit')
    assert_equal 'emitted', @transfer.status
    step('import')
    assert_equal ['posting', '20'], @transfer.values_at(:status, :in_note_id)
    assert_equal({ 'deposit' => 5, 'tiny' => 5, 'reserved' => 0, 'shopify' => 5 }, @transfer.stock_before['SKU1'])

    assert_enqueued_jobs(3, only: CustomAutomations::PurchaseTransferStockJob) { service.run('post_stock') }
    assert_equal 'completed', @transfer.reload.status
    assert_equal [[:import, xml], [:post, '20']], @target.calls
  end

  test 'sem a natureza de transferência cadastrada não cria a nota (sairia como venda)' do
    ENV.delete(CustomAutomations::FernandaFarahTransferNote::NATUREZA_ID_ENV)
    step('create_note')
    assert_equal 'pending', @transfer.status
    assert_match(/natureza de operação de transferência/, @transfer.error_message)
    assert_empty @source.calls
  end

  test 'SKU que não existe na 03 para antes de criar a nota' do
    @target.missing = true
    step('create_note')
    assert_equal 'pending', @transfer.status
    assert_match 'não existe na 03', @transfer.error_message
    assert_empty @source.calls
  end

  test 'token de outra empresa para antes de criar a nota' do
    @source = FakeTiny.new(TARGET)
    step('create_note')
    assert_match 'outra empresa', @transfer.error_message
    assert_empty @source.calls
  end

  test 'sem resposta do Tiny pede conferência e não cria outra nota' do
    @source.failures[:create] = Net::ReadTimeout.new
    step('create_note')
    assert_equal 'check_creating', @transfer.status
    assert_not @transfer.claim!('create_note')
  end

  test 'job repetido depois de reinício não refaz o passo' do
    @transfer.claim!('create_note')
    @transfer.update!(step_started_at: 1.minute.ago)
    service.run('create_note')
    assert_equal 'check_creating', @transfer.reload.status
    assert_empty @source.calls
  end

  test 'nota não autorizada ou para outro CNPJ não avança' do
    @transfer.update!(status: 'created', out_note_id: '10')
    @source.xml = xml(status: '204')
    step('emit')
    assert_equal 'created', @transfer.status

    @transfer.update!(status: 'emitted')
    @source.xml = xml(dest: '99999999000199')
    step('import')
    assert_equal 'emitted', @transfer.status
    assert_empty @target.calls
  end

  def orders_with(list: [], found: nil)
    Object.new.tap do |orders|
      orders.define_singleton_method(:fulfilled) { |since:| list }
      orders.define_singleton_method(:find) { |_id| found }
    end
  end

  test 'ordem da API v3 busca as linhas no Tiny e só vale se ainda estiver atendida' do
    @transfer.update!(lines: [])
    @orders = orders_with(found: { 'situacao' => '0', 'itens' => [] })
    step('create_note')
    assert_match 'não está mais como Atendida', @transfer.error_message

    @orders = orders_with(found: { 'situacao' => '1', 'itens' => [{ 'produto' => { 'id' => 3 }, 'quantidade' => 4.0, 'preco' => 50.5 }] })
    step('create_note')
    assert_equal ['created', 202], @transfer.values_at(:status, :note_total)
  end

  test 'lista só ordens atendidas a partir de 01/12/2026, sem repetir a informada à mão' do
    list = [['5', '2026-12-01', 1], ['6', '2026-11-30', 1], ['7', '2026-12-03', 0], ['9', '2026-12-02', 1]]
           .map { |id, data, s| { 'id' => "t#{id}", 'numero' => id, 'data' => data, 'situacao' => s } }
    2.times { CustomAutomations::PurchaseTransferSync.new(@client, orders: orders_with(list:)).call }
    assert_equal %w[1 t5], @client.tiny_transfers.pluck(:tiny_order_id).sort
  end

  test 'lê as linhas coladas e recusa número ambíguo' do
    parsed = CustomAutomations::PurchaseLines.new("SKU;Qtd;Valor\nA1;10;189,90\nB2\t2\tR$ 1.234,56\nC3;3;12.5\n")
    assert_empty parsed.errors
    assert_equal [%w[A1 10.0 189.9], %w[B2 2.0 1234.56], %w[C3 3.0 12.5]], parsed.lines.map(&:values)
    ['A1;1.234;10', 'A1;0;10', 'A1;2', ';2;10', 'A1;2;10;9', ''].each { |text| assert CustomAutomations::PurchaseLines.new(text).errors.any?, text }
  end
end
