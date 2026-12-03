require 'test_helper'

class TinyTransfersControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
    @transfer = @client.tiny_transfers.create!(tiny_order_id: '1', order_number: '900', order_date: Date.new(2026, 12, 2))
  end

  test 'mostra a lista com os botões e o estoque' do
    @client.tiny_transfers.create!(tiny_order_id: '2', order_number: '901', order_date: Date.new(2026, 12, 2), status: 'check_importing')
    @client.tiny_transfers.create!(tiny_order_id: '3', order_number: '902', order_date: Date.new(2026, 12, 2), status: 'completed',
                                   items: [{ 'sku' => 'A', 'quantity' => '2' }], stock_before: { 'A' => { 'shopify' => 1 } })
    get custom_automations_path(tab: 'tiny_purchase_transfer')
    assert_response :success
    ['Gerar nota de transferência', 'Já foi feito', 'Reler estoque agora', 'Adicionar à lista'].each { |text| assert_includes response.body, text }
  end

  def add(number: '950', date: '2026-12-02', lines: 'A1;2;10,50')
    post tiny_transfers_path, params: { order_number: number, order_date: date, lines: }
  end

  test 'adiciona a ordem sem criar nota e recusa repetida, antiga ou com linha inválida' do
    assert_no_enqueued_jobs(only: CustomAutomations::PurchaseTransferJob) { add }
    transfer = @client.tiny_transfers.find_by!(order_number: '950')
    assert_equal ['pending', 21], transfer.values_at(:status, :order_total)

    assert_no_difference -> { TinyTransfer.count } do
      add
      add(number: '951', date: '2026-11-30')
      add(number: '952', lines: 'A1;x;1')
      add(number: '')
    end
    delete tiny_transfer_path(transfer)
    assert_not TinyTransfer.exists?(transfer.id)
  end

  test 'não remove ordem que já começou' do
    @transfer.update!(status: 'created', out_note_id: '1')
    delete tiny_transfer_path(@transfer)
    assert TinyTransfer.exists?(@transfer.id)
  end

  test 'dois cliques começam o passo uma vez só e passo fora de ordem é recusado' do
    assert_enqueued_jobs(1, only: CustomAutomations::PurchaseTransferJob) do
      2.times { post run_tiny_transfer_path(@transfer, step: 'create_note') }
      post run_tiny_transfer_path(@transfer, step: 'emit')
    end
    assert_equal 'creating', @transfer.reload.status
  end

  test 'conferência exige o id da nota ou libera de novo' do
    @transfer.update!(status: 'check_creating')
    post resolve_tiny_transfer_path(@transfer), params: { done: '1' }
    assert_equal 'check_creating', @transfer.reload.status
    post resolve_tiny_transfer_path(@transfer), params: { done: '1', note_id: '44' }
    assert_equal %w[created 44], @transfer.reload.values_at(:status, :out_note_id)
  end

  test 'ordem de outra loja não é acessível' do
    other = Client.create!(name: 'Outra', email: "o-#{SecureRandom.hex(4)}@example.com")
    transfer = other.tiny_transfers.create!(tiny_order_id: '1', order_date: Date.new(2026, 12, 2))
    post run_tiny_transfer_path(transfer, step: 'create_note')
    assert_response :not_found
    assert_equal 'pending', transfer.reload.status
  end

  test 'andamento da sincronização de estoque' do
    get stock_sync_status_custom_automations_path
    assert_equal 'idle', response.parsed_body['state']

    post run_routine_custom_automations_path(kind: 'tiny_stock_sync')
    get stock_sync_status_custom_automations_path
    assert_equal 'queued', response.parsed_body['state']

    setting = CustomAutomationSetting.for(@client, 'tiny_stock_sync')
    now = Time.current
    setting.update!(settings: { 'running_since' => now.iso8601, 'started_at' => (now - 100).iso8601, 'last_duration' => 200 })
    get stock_sync_status_custom_automations_path
    assert_equal 'running', response.parsed_body['state']
    assert_in_delta 50, response.parsed_body['percent'], 2

    setting.update!(settings: setting.settings.merge('started_at' => (now - 900).iso8601))
    assert_equal 99, CustomAutomations::StockSyncProgress.new(setting).to_h[:percent]
    get custom_automations_path(tab: 'tiny_stock_sync')
    assert_includes response.body, 'Sincronizando agora'
  end
end
