require 'test_helper'

class TinyStoreOrdersControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    @source = @client.tiny_accounts.create!(name: '03 - E-commerce', cnpj: '20203489000378')
    @order = @client.tiny_store_orders.create!(source_order_id: '10', source_order_number: '7800', shopify_order_id: 'gid://shopify/Order/555', shopify_order_name: '#1001',
                                               order_date: Date.new(2026, 12, 30), customer_name: 'Ana', total: 190, status: 'pending', items: [{ 'sku' => 'A1', 'quantity' => 2 }])
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
  end

  test 'a aba mostra o pedido e a rotina desligada; a Venda → Compra saiu' do
    get custom_automations_path(tab: 'tiny_store_orders')
    assert_response :success
    ['Pedidos Belvedere', '#1001', 'Passar para a 02', 'Criar sem emitir', 'Desligada', '/webhooks/tiny/'].each { |t| assert_includes response.body, t }
    assert_not_includes response.body, 'Venda → Compra'
  end

  test 'dois cliques passam o pedido uma vez só' do
    assert_enqueued_jobs(1, only: CustomAutomations::StoreOrderJob) { 2.times { post run_tiny_store_order_path(@order, review: '1') } }
    assert_equal ['processing', true], @order.reload.values_at(:status, :review)
  end

  test 'ignora e volta; com pedido criado na 02 não ignora' do
    post ignore_tiny_store_order_path(@order)
    assert_equal 'ignored', @order.reload.status
    post ignore_tiny_store_order_path(@order)
    assert_equal 'waiting', @order.reload.status
    @order.update!(status: 'error', target_order_id: '901')
    post ignore_tiny_store_order_path(@order)
    assert_equal 'error', @order.reload.status
  end

  test 'webhook: o da 03 adianta a rotina, o de outra empresa só responde, falso é recusado' do
    url = ->(account) { tiny_webhook_path(token: account.signed_id(purpose: :tiny_webhook)) }
    assert_enqueued_with(job: CustomAutomations::RoutineJob, args: ['tiny_store_orders', @client.id]) { post url.call(@source), params: { id: 1 }, as: :json }
    assert_response :ok
    other = @client.tiny_accounts.create!(name: '01', cnpj: '20203489000106')
    assert_no_enqueued_jobs { post url.call(other), params: {}, as: :json }
    assert_response :ok
    post tiny_webhook_path(token: 'falso')
    assert_response :not_found
  end
end
