require 'test_helper'

class CustomAutomations::EntryNoteTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  SOURCE = '20203489000106'.freeze
  TARGET = '20203489000378'.freeze
  XML_ID = '922408903'.freeze

  # Um Tiny (uma empresa) de mentira: produtos por código, notas de saída e XMLs.
  class FakeTiny
    attr_reader :calls
    attr_accessor :existing, :parents, :similar, :failures, :natureza, :rows, :xmls, :entries

    def initialize(cnpj)
      @cnpj = cnpj
      @calls = []
      @existing = {}
      @parents = {} # código => id do produto pai com o mesmo código
      @similar = []
      @failures = {}
      @rows = []
      @xmls = {}
      @entries = {} # [numero, serie, cnpj de quem emitiu] => id da nota de entrada
      @natureza = 'Transferência de Produto Acabado entre filial'
    end

    def hit(name, *args)
      @calls << [name, *args]
      raise @failures.delete(name) if @failures[name]
    end

    def account_info = { 'cnpj_cpf' => @cnpj }
    def find_product_by_code(code) = (id = existing[code]) && { 'id' => id, 'nome' => "Produto #{code}", 'codigo' => code }

    def products_with_code(code)
      [(parents[code] && { 'id' => parents[code], 'nome' => "Pai #{code}", 'codigo' => code, 'tipoVariacao' => 'P' }),
       (existing[code] && { 'id' => existing[code], 'nome' => "Produto #{code}", 'codigo' => code, 'tipoVariacao' => 'V' })].compact
    end
    def search_products(term = nil, gtin: nil) = gtin ? [] : similar.select { |p| p['nome'] == term }

    # O Tiny cadastra mesmo quando a resposta não chega.
    def create_product(attributes)
      existing[attributes['codigo']] = "new-#{attributes['codigo']}"
      hit(:create_product, attributes)
      existing[attributes['codigo']]
    end

    def import_supplier_xml(xml) = hit(:import, xml.size) || '900'
    def find_entry_invoice(number:, series:, issuer_cnpj:) = hit(:find_entry, number) || entries[[number.to_s, series.to_s, issuer_cnpj]]
    def invoice(_id) = { 'natureza_operacao' => natureza }
    def post_invoice_stock(id) = hit(:post, id)
    def outgoing_invoices_page(since, _page) = hit(:search, since) || [rows, 1]
    def invoice_xml(id) = hit(:xml, id) || xmls.fetch(id) { raise CustomAutomations::TinyApi::Error, 'sem XML autorizado' }
  end

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @matriz = @client.tiny_accounts.create!(name: '01', cnpj: SOURCE, api_token: 'a')
    @ecommerce = @client.tiny_accounts.create!(name: '03', cnpj: TARGET, api_token: 'b')
    @xml = file_fixture('nfe_transferencia_01_03.xml').read
    @source = FakeTiny.new(SOURCE)
    @target = FakeTiny.new(TARGET)
    @target.existing = { '25201511002498' => '11', '25201511002639' => '12', '25201511003529' => '13' }
    # Rotina começou antes da emissão (09/12 16:47).
    CustomAutomationSetting.for(@client, 'tiny_entry_notes').update!(settings: { 'started_at' => '2026-12-09T08:00:00-03:00' })
  end

  def sync(rows: [{ 'id' => XML_ID, 'cliente' => { 'cpf_cnpj' => '20.203.489/0003-78' }, 'descricao_situacao' => 'Autorizada' }])
    @source.rows = rows
    @source.xmls[XML_ID] = @xml
    travel_to(Time.zone.parse('2026-12-10 10:00')) { CustomAutomations::EntryNoteSync.new(@client, apis: { SOURCE => @source, TARGET => @target }).call }
  end

  def step(note, step)
    note.reload
    note.claim!(step) unless note.status == TinyEntryNote::STEPS[step].last
    CustomAutomations::EntryNote.new(note, api: @target, notes: @target).run(step)
    note.reload
  end

  test 'acha a transferência da 01 para a 03, dá entrada sozinha criando só o que falta e espera o botão do estoque' do
    assert_enqueued_with(job: CustomAutomations::EntryNoteJob) { sync }
    note = @client.tiny_entry_notes.sole
    assert_equal ['importing', '6531', XML_ID, @matriz, @ecommerce, 4], [note.status, note.number, note.source_note_id, note.source_account, note.tiny_account, note.items.size]
    assert_equal Date.new(2026, 12, 9), @source.calls.find { |c| c.first == :search }.last, 'pesquisa desde o início (ou os últimos 3 dias)'

    step(note, 'import')
    assert_equal %w[imported 900], note.values_at(:status, :in_note_id)
    created = @target.calls.select { |c| c.first == :create_product }.map(&:last)
    assert_equal [{ 'codigo' => '25201511002640', 'nome' => 'Blusa em Crepe Gola Alta - PRETO - M-38-40', 'unidade' => 'UN', 'preco' => '980.0',
                    'ncm' => '61044300', 'origem' => '0' }], created
    assert_equal %w[found found found created], note.items.map { |i| i['match'] }
    assert_not @target.calls.any? { |c| c.first == :post }, 'estoque só pelo botão'

    step(note, 'post_stock')
    assert_equal 'completed', note.status
    assert_equal [:post, '900'], @target.calls.last

    assert_no_difference -> { TinyEntryNote.count } do
      assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { sync }
    end
    assert_equal 1, @source.calls.count { |c| c.first == :xml }, 'não baixa o XML de novo'
  end

  test 'nota de outra natureza ou de antes do início fica fora; venda para cliente nem é guardada nem baixada de novo' do
    @xml = @xml.sub('<natOp>Transferencia de Produto Acabado entre filial', '<natOp>Transferencia de mercadoria')
    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { sync }
    assert_equal 'skipped', @client.tiny_entry_notes.sole.status

    TinyEntryNote.delete_all
    CustomAutomationSetting.for(@client, 'tiny_entry_notes').update!(settings: { 'started_at' => '2026-12-09T17:00:00-03:00' })
    @xml = file_fixture('nfe_transferencia_01_03.xml').read
    sync
    assert_equal ['skipped', 'Emitida antes de a rotina começar.'], @client.tiny_entry_notes.sole.values_at(:status, :error_message)

    TinyEntryNote.delete_all
    @source.calls.clear
    @xml = @xml.sub('<dest><CNPJ>20203489000378', '<dest><CNPJ>11111111000111')
    2.times { sync(rows: [{ 'id' => XML_ID }]) }
    assert_equal 0, TinyEntryNote.count
    assert_equal 1, @source.calls.count { |c| c.first == :xml }
    sync(rows: [{ 'id' => '1', 'cliente' => { 'cpf_cnpj' => '11.111.111/0001-11' } }, { 'id' => '2', 'cliente' => { 'cpf_cnpj' => TARGET }, 'descricao_situacao' => 'Cancelada' }])
    assert_equal 1, @source.calls.count { |c| c.first == :xml }, 'nem baixa nota de outro destinatário ou cancelada'
  end

  test 'na primeira vez marca o início e só pega o que vier depois' do
    CustomAutomationSetting.for(@client, 'tiny_entry_notes').update!(settings: {})
    sync
    assert_equal Time.zone.parse('2026-12-10 10:00'), Time.zone.parse(CustomAutomationSetting.for(@client, 'tiny_entry_notes').settings['started_at'])
    assert_equal 'skipped', @client.tiny_entry_notes.sole.status
  end

  test 'nota ainda sem XML autorizado fica para a próxima rodada; ordem da Compra → 03 é pulada' do
    @source.rows = [{ 'id' => '5' }]
    travel_to(Time.zone.parse('2026-12-10 10:00')) { CustomAutomations::EntryNoteSync.new(@client, apis: { SOURCE => @source, TARGET => @target }).call }
    assert_equal 0, TinyEntryNote.count

    @client.tiny_transfers.create!(tiny_order_id: '1', order_number: '1', order_date: Date.new(2026, 12, 2), out_note_id: XML_ID, status: 'completed')
    sync
    assert_equal 0, TinyEntryNote.count
  end

  test 'produto parecido com outro código trava a entrada até alguém conferir' do
    @target.existing.delete('25201511003529')
    @target.similar = [{ 'id' => '50', 'codigo' => '10409', 'nome' => 'Calca Alfaiataria com Pregas - BEGE - M-38-40' }]
    sync
    note = step(@client.tiny_entry_notes.sole, 'import')
    assert_equal 'conflict', note.status
    assert_match '25201511003529: há produto parecido', note.error_message
    assert_match '10409', note.items[1]['similar']
    assert_empty @target.calls.select { |c| c.first.in?(%i[create_product import]) }, 'nada é cadastrado'

    CustomAutomations::EntryNote.start(note, 'import', create_conflicts: true)
    step(note, 'import')
    assert_equal 'imported', note.status
    assert_equal %w[25201511003529 25201511002640], @target.calls.select { |c| c.first == :create_product }.map { |c| c.last['codigo'] }
  end

  test 'código que também é de um produto pai trava a entrada sem criar mesmo assim; depois da troca no Tiny entra' do
    @target.parents = { '25201511002498' => '70' }
    sync
    note = step(@client.tiny_entry_notes.sole, 'import')
    assert_equal 'conflict', note.status
    assert_match '25201511002498: o código também é de um produto pai', note.error_message
    item = note.items.find { |i| i['code'] == '25201511002498' }
    assert_equal ['parent', '11', 'id 70 (Pai 25201511002498)'], item.values_at('match', 'tiny_id', 'parent')
    assert_empty @target.calls.select { |c| c.first.in?(%i[create_product import]) }, 'nada é cadastrado nem importado'
    assert_equal 0, CustomAutomations::EntryNote.as_json(note)[:conflicts], 'sem o botão Criar mesmo assim'

    CustomAutomations::EntryNote.start(note, 'import', create_conflicts: true)
    step(note, 'import')
    assert_equal 'conflict', note.status, 'criar mesmo assim não passa por cima do pai'

    @target.parents = {}
    CustomAutomations::EntryNote.start(note, 'import')
    step(note, 'import')
    assert_equal 'imported', note.status
    assert_equal ['found', nil], note.items.find { |i| i['code'] == '25201511002498' }.values_at('match', 'parent')
  end

  test 'sem resposta ao cadastrar pesquisa antes de seguir; sem resposta na entrada pede conferência; erro espera o botão' do
    sync
    note = @client.tiny_entry_notes.sole
    @target.failures[:create_product] = Timeout::Error.new
    step(note, 'import')
    assert_equal 'imported', note.status
    assert_equal 1, @target.calls.count { |c| c.first == :create_product }

    note.update_columns(status: 'error', in_note_id: nil)
    @target.failures[:import] = Timeout::Error.new
    step(note, 'import')
    assert_equal 'check_importing', note.status
    assert_raises(CustomAutomations::EntryNote::Error) { CustomAutomations::EntryNote.resolve(note, true, '') }
    CustomAutomations::EntryNote.resolve(note, false)
    assert_equal 'error', note.reload.status
    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { sync } # erro não volta sozinho para a fila

    @target.failures[:import] = CustomAutomations::TinyApi::Error.new('Nota já cadastrada')
    step(note, 'import')
    assert_equal ['error', 'Nota já cadastrada'], note.values_at(:status, :error_message)
    CustomAutomations::EntryNote.toggle_ignore(note)
    assert_equal 'ignored', note.reload.status
  end

  test 'estoque lançado à mão conclui a nota sem chamar o Tiny; só depois da entrada' do
    sync
    note = @client.tiny_entry_notes.sole
    assert_raises(CustomAutomations::EntryNote::Error) { CustomAutomations::EntryNote.mark_stock_posted(note) }

    step(note, 'import')
    assert_equal 'imported', note.status
    calls = @target.calls.size
    travel_to(Time.zone.parse('2026-12-11 10:00')) { CustomAutomations::EntryNote.mark_stock_posted(note) }
    assert_equal ['completed', Time.zone.parse('2026-12-11 10:00')], note.reload.values_at(:status, :stock_posted_at)
    assert_equal calls, @target.calls.size
    assert_raises(CustomAutomations::EntryNote::Error) { CustomAutomations::EntryNote.mark_stock_posted(note) }
  end

  test 'entrada já feita não entra de novo; resposta sem clareza é resolvida pela pesquisa' do
    sync
    note = @client.tiny_entry_notes.sole
    @target.entries[%W[6531 2 #{SOURCE}]] = '777'
    step(note, 'import')
    assert_equal %w[imported 777], note.values_at(:status, :in_note_id)
    assert_match 'já tinha entrada', note.error_message
    assert_empty @target.calls.select { |c| c.first.in?(%i[create_product import]) }

    note.update_columns(status: 'error', in_note_id: nil)
    @target.entries.clear
    other = FakeTiny.new(TARGET)
    other.existing = @target.existing
    other.failures[:import] = CustomAutomations::TinyApi::UnclearResponse.new('resposta inválida')
    other.define_singleton_method(:find_entry_invoice) { |**| hit(:find_entry) || (calls.any? { |c| c.first == :import } ? '901' : nil) }
    note.claim!('import')
    CustomAutomations::EntryNote.new(note, api: other, notes: other).run('import')
    assert_equal %w[imported 901], note.reload.values_at(:status, :in_note_id)
  end

  test 'sem a v3 conectada no destino a nota volta para a fila sem chamar o Tiny e entra depois da conexão' do
    sync
    note = @client.tiny_entry_notes.sole
    CustomAutomations::EntryNote.new(note, api: @target).run('import')
    assert_equal 'pending', note.reload.status
    assert_match 'Esperando a conexão da 03', note.error_message
    assert_empty @target.calls.reject { |c| c.first == :search }, 'não pesquisa produtos nem inclui nada'

    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { sync }
    @ecommerce.update!(app_client_id: 'id', app_client_secret: 's')
    @ecommerce.update!(refresh_token: 'r')
    assert_enqueued_jobs(1, only: CustomAutomations::EntryNoteJob) { sync }
    assert_equal 'importing', note.reload.status
  end

  test 'avisa quando a nota entra com outra natureza e recusa token de outra empresa' do
    sync
    note = @client.tiny_entry_notes.sole
    @target.natureza = 'Compra para comercialização'
    step(note, 'import')
    assert_equal 'imported', note.status
    assert_match 'Troque para "Transferência de Produto Acabado entre filial"', note.error_message

    note.update_columns(status: 'error', in_note_id: nil)
    note.claim!('import')
    CustomAutomations::EntryNote.new(note, api: FakeTiny.new("11111111000111"), notes: @target).run('import')
    assert_equal 'error', note.reload.status
    assert_match 'é de outra empresa', note.error_message
  end

  test 'com o lançamento automático ligado o estoque entra logo depois da entrada; entrada já existente ou outra natureza esperam o botão' do
    assert_not CustomAutomations::EntryNote.auto_stock?(@client), 'nasce desligado'
    assert CustomAutomations::EntryNote.toggle_auto_stock(@client)
    assert_equal '2026-12-09T08:00:00-03:00', CustomAutomationSetting.for(@client, 'tiny_entry_notes').settings['started_at'], 'não apaga o resto'

    sync
    note = @client.tiny_entry_notes.sole
    assert_enqueued_with(job: CustomAutomations::EntryNoteJob, args: [note.id, 'post_stock']) { step(note, 'import') }
    assert_equal 'posting', note.status
    step(note, 'post_stock')
    assert_equal 'completed', note.status
    assert_equal [:post, '900'], @target.calls.last

    note.update!(status: 'pending', in_note_id: nil, stock_posted_at: nil)
    @target.entries[%w[6531 2] + [SOURCE]] = '777'
    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { step(note, 'import') }
    assert_equal %w[imported 777], note.values_at(:status, :in_note_id)

    @target.entries.clear
    @target.natureza = 'Venda'
    note.update!(status: 'pending', in_note_id: nil)
    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { step(note, 'import') }
    assert_equal 'imported', note.status

    assert_not CustomAutomations::EntryNote.toggle_auto_stock(@client)
    @target.natureza = 'Transferência de Produto Acabado entre filial'
    note.update!(status: 'pending', in_note_id: nil)
    assert_no_enqueued_jobs(only: CustomAutomations::EntryNoteJob) { step(note, 'import') }
    assert_equal 'imported', note.status
  end
end
