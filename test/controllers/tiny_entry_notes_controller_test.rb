require 'test_helper'

class TinyEntryNotesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    matriz = @client.tiny_accounts.create!(name: '01 - Matriz', cnpj: '20203489000106')
    ecommerce = @client.tiny_accounts.create!(name: '03 - E-commerce', cnpj: '20203489000378')
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
    @note = @client.tiny_entry_notes.create!(source_account: matriz, source_note_id: '922408903', tiny_account: ecommerce, access_key: 'k',
                                             number: '6531', series: '2', xml: '<x/>', status: 'imported', in_note_id: '9',
                                             items: [{ 'code' => 'A', 'name' => 'Blusa', 'quantity' => '1', 'unit_value' => '10', 'match' => 'created', 'tiny_id' => '5' }])
  end

  test 'mostra a conferência com o botão de lançar estoque; nota fora da regra não aparece' do
    @client.tiny_entry_notes.create!(source_account: @note.source_account, source_note_id: '2', tiny_account: @note.tiny_account, access_key: 'z',
                                     number: '7777', xml: '<x/>', status: 'skipped')
    get custom_automations_path(tab: 'tiny_entry_notes')
    assert_response :success
    ['Notas de Entrada', '01 - Matriz → 03 - E-commerce', 'Lançar estoque', 'Criado agora', 'Verificar agora', '1 nota entre as filiais ficou fora da regra'].each do |text|
      assert_includes response.body, text
    end
    assert_not_includes response.body, '7777'
  end

  test 'dois cliques lançam o estoque uma vez só e passo fora de ordem é recusado' do
    assert_enqueued_jobs(1, only: CustomAutomations::EntryNoteJob) do
      2.times { post run_tiny_entry_note_path(@note, step: 'post_stock') }
    end
    assert_equal 'posting', @note.reload.status
    post run_tiny_entry_note_path(@note, step: 'import')
    assert_match 'já mudou de situação', flash[:alert]
    post ignore_tiny_entry_note_path(@note)
    assert_match 'ainda não deu entrada', flash[:alert]
  end

  test 'estoque já lançado conclui sem fila e o filtro por período esconde as notas de fora' do
    assert_no_enqueued_jobs { post stock_posted_tiny_entry_note_path(@note) }
    assert_equal 'completed', @note.reload.status
    post stock_posted_tiny_entry_note_path(@note)
    assert_match 'ainda não lançou o estoque', flash[:alert]

    @note.update!(issued_at: Time.zone.parse('2026-10-05 10:00'))
    get custom_automations_path(tab: 'tiny_entry_notes', periodo: '7d')
    assert_response :success
    assert_includes response.body, 'Nenhuma nota em: últimos 7 dias.'
    get custom_automations_path(tab: 'tiny_entry_notes', periodo: '2026-10')
    assert_includes response.body, '6531'
    assert_includes response.body, 'Página 1 de 1 · 1 nota'
  end

  test 'outro cliente não vê a aba' do
    @client.update!(name: 'Outra Loja')
    post run_tiny_entry_note_path(@note, step: 'post_stock')
    assert_redirected_to custom_automations_path
    assert_equal 'imported', @note.reload.status
  end

  test 'chave de lançamento automático do estoque liga e desliga' do
    get custom_automations_path(tab: 'tiny_entry_notes')
    assert_includes response.body, 'Lançar estoque automaticamente'
    post auto_stock_tiny_entry_notes_path
    assert_equal 'Lançamento automático do estoque ligado.', flash[:notice]
    assert CustomAutomations::EntryNote.auto_stock?(@client)
    post auto_stock_tiny_entry_notes_path
    assert_not CustomAutomations::EntryNote.auto_stock?(@client)
  end
end
