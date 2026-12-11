require 'test_helper'

# Filtro por período e paginação da lista de Notas de Entrada (CRM e app Shopify).
class CustomAutomations::EntryNoteListTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @matriz = @client.tiny_accounts.create!(name: '01', cnpj: '20203489000106')
    @ecommerce = @client.tiny_accounts.create!(name: '03', cnpj: '20203489000378')
  end

  def note(number, issued_at, status: 'imported')
    @client.tiny_entry_notes.create!(source_account: @ecommerce, tiny_account: @matriz, source_note_id: number, access_key: "k#{number}",
                                     number:, xml: '<x/>', status:, issued_at: Time.zone.parse(issued_at))
  end

  def list(**params)
    CustomAutomations::EntryNoteList.new(@client, params, today: Date.new(2026, 12, 11))
  end

  test 'mostra todas por padrão, da mais recente para a mais antiga, sem as fora da regra' do
    note('1', '2026-10-05 10:00')
    note('2', '2026-12-10 18:00')
    note('3', '2026-12-01 09:00')
    note('4', '2026-12-11 09:00', status: 'skipped')
    result = list
    assert_equal 'all', result.period
    assert_equal %w[2 3 1], result.notes.map(&:number)
    assert_equal [1, 1, 3], [result.page, result.pages, result.total]
  end

  test 'filtra pelos últimos dias e por mês; período inválido volta para todas' do
    note('1', '2026-10-05 10:00')
    note('2', '2026-12-10 18:00')
    note('3', '2026-11-20 09:00')
    assert_equal %w[2], list(periodo: '7d').notes.map(&:number)
    assert_equal %w[2 3], list(periodo: '30d').notes.map(&:number)
    assert_equal %w[3], list(periodo: '2026-11').notes.map(&:number)
    assert_equal %w[2 3 1], list(periodo: 'xyz').notes.map(&:number)

    options = list.period_options
    assert_equal ['all', '7d', '30d', '90d', '2026-12', '2026-11', '2026-10'], options.keys
    assert_equal 'dezembro de 2026', options['2026-12']
  end

  test 'pagina de 20 em 20 e página fora do limite vai para a última' do
    25.times { |i| note((100 + i).to_s, "2026-12-01 10:#{i.to_s.rjust(2, '0')}") }
    first = list
    assert_equal [1, 2, 25, 20], [first.page, first.pages, first.total, first.notes.size]
    assert_equal '124', first.notes.first.number
    last = list(pagina: '9')
    assert_equal [2, 5, '104'], [last.page, last.notes.size, last.notes.first.number]
  end
end
