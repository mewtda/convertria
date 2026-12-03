require 'test_helper'

class OrderConfirmations::ProcessJobTest < ActiveJob::TestCase
  setup do
    @client = Client.create!(name: 'Fernanda Farah', email: "l-#{SecureRandom.hex(4)}@example.com", active: true,
                             shopify_shop_url: 'x.myshopify.com', shopify_access_token: 't')
    @automation = @client.automations.create!(
      name: 'Pedido', kind: 'order_confirmation', start_date: Date.current - 2, no_end_date: true, active: true,
      order_confirmation_messages_attributes: [{ channel: 'email', delay_minutes: 10, subject: 'Pedido {pedido}', body: 'Olá, {nome}' }]
    )
    @automation.update_columns(activated_at: 3.hours.ago)
    @message = @automation.order_confirmation_messages.first
    @message.update_columns(created_at: 3.hours.ago)
  end

  def node(attrs = {})
    { 'legacyResourceId' => '1', 'name' => '#1001', 'createdAt' => 2.hours.ago.iso8601, 'cancelledAt' => nil,
      'displayFinancialStatus' => 'PAID', 'sourceName' => 'web', 'email' => 'ana@example.com', 'phone' => nil,
      'totalPriceSet' => { 'shopMoney' => { 'amount' => '199.90' } }, 'customer' => { 'firstName' => 'ana maria' },
      'shippingAddress' => { 'firstName' => 'Ana', 'phone' => '16992375432' }, 'billingAddress' => nil,
      'transactions' => [{ 'kind' => 'SALE', 'status' => 'SUCCESS', 'processedAt' => 30.minutes.ago.iso8601 }] }.merge(attrs)
  end

  def run_with(*nodes)
    shopify = Object.new
    shopify.define_singleton_method(:query) { |_q| { 'orders' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => nodes } } }
    Shopify::Client.stub(:new, ->(_c) { shopify }) { OrderConfirmations::ProcessJob.perform_now }
  end

  def deliveries = @client.order_confirmation_deliveries

  test 'agenda pelo horário do pagamento e envia uma vez por pedido' do
    run_with(node)
    run_with(node)

    delivery = deliveries.sole
    assert_equal ['Ana', '#1001', 'pending'], [delivery.first_name, delivery.order_number, delivery.status]
    assert_in_delta 20.minutes.ago, delivery.scheduled_at, 5
    assert_enqueued_with(job: OrderConfirmations::SendJob, args: [delivery.id])
  end

  test 'antes do tempo configurado só agenda' do
    @message.update!(delay_minutes: 60)
    assert_no_enqueued_jobs(only: OrderConfirmations::SendJob) { run_with(node) }
    assert_equal 1, deliveries.pending.count
  end

  test 'ignora Pix não pago, PDV e pedido anterior à ativação' do
    run_with(node('displayFinancialStatus' => 'PENDING'), node('sourceName' => 'pos'), node('createdAt' => 4.hours.ago.iso8601))
    assert_equal 0, deliveries.count
  end

  test 'pedido cancelado antes do envio cancela a mensagem' do
    @message.update!(delay_minutes: 60)
    run_with(node)
    run_with(node('cancelledAt' => Time.current.iso8601))
    assert_equal 'cancelled', deliveries.sole.status
  end

  test 'modo teste só aceita o e-mail de teste' do
    @automation.update_columns(test_email: 'eu@example.com')
    run_with(node, node('legacyResourceId' => '2', 'email' => 'Eu@example.com'))
    assert_equal '2', deliveries.sole.shopify_order_id
  end

  test 'sair do modo teste conta como nova ativação' do
    @automation.update!(test_email: 'eu@example.com')
    @automation.update_columns(activated_at: 3.hours.ago)
    @automation.update!(test_email: '')
    run_with(node)
    assert_equal 0, deliveries.count
  end

  test 'sem e-mail registra a falha' do
    run_with(node('email' => nil))
    assert_equal ['failed', 'Pedido sem e-mail'], deliveries.sole.values_at(:status, :error_message)
  end

  test 'Shopify fora do ar não envia nem derruba o job' do
    run_with(node)
    clear_enqueued_jobs
    Shopify::Client.stub(:new, ->(_c) { raise 'fora do ar' }) { OrderConfirmations::ProcessJob.perform_now }
    assert_no_enqueued_jobs
  end

  test 'mais de 24 horas atrasada expira' do
    run_with(node)
    deliveries.sole.update!(scheduled_at: 25.hours.ago)
    run_with
    assert_equal 'expired', deliveries.sole.status
  end
end
