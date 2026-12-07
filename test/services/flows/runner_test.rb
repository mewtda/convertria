require 'test_helper'
require_relative '../../support/flow_test_helper'

class Flows::RunnerTest < ActiveSupport::TestCase
  include FlowTestHelper
  include ActiveJob::TestHelper

  # Envio de mentira: registra a entrega como enviada (o envio de verdade tem teste próprio).
  class FakeSender
    def self.calls = @calls ||= []

    def initialize(run, step_id)
      @run = run
      @step_id = step_id
    end

    def deliver
      self.class.calls << @step_id
      return :sent if @run.deliveries.exists?(step_id: @step_id)

      @run.deliveries.create!(flow: @run.flow, client: @run.client, step_id: @step_id, channel: 'email', status: 'sent',
                              sent_at: Time.current)
      :sent
    end
  end

  setup do
    FakeSender.calls.clear
    @client = flow_client
    @template = flow_email_template(@client)
    @customer = Customer.create!(name: 'Ana', email: 'ana@example.com', client: @client)
    @profile = CustomerProfile.create!(client: @client, customer: @customer, email: 'ana@example.com', refreshed_at: Time.current)
  end

  def build_flow(steps, attrs = {})
    flow = flow_record(@client, { definition: flow_definition(steps) }.merge(attrs))
    flow.update_columns(status: 'live', activated_at: 1.day.ago)
    flow
  end

  def start(flow, attrs = {})
    flow.runs.create!({ client: @client, customer_profile: @profile, email: 'ana@example.com', name: 'Ana',
                        current_step_id: flow.definition['start'], next_run_at: Time.current, entered_at: Time.current }
                      .merge(attrs))
  end

  def advance(run, sender: FakeSender)
    Flows::Runner.new(run, senders: { 'email' => sender, 'whatsapp' => sender }).advance!
    run.reload
  end

  def email(id, nxt) = { type: 'email', email_template_id: @template.id, next: nxt }

  test 'envia, espera 10 dias e só então envia o segundo' do
    flow = build_flow('s1' => email('s1', 's2'), 's2' => { type: 'delay', amount: 10, unit: 'days', next: 's3' },
                      's3' => email('s3', nil))
    run = advance(start(flow))

    assert_equal %w[s1], FakeSender.calls
    assert_equal 's3', run.current_step_id
    assert_in_delta 10.days.from_now, run.next_run_at, 5
    assert run.active?

    travel 10.days + 1.minute do
      run = advance(run)
      assert_equal %w[s1 s3], FakeSender.calls
      assert_equal 'completed', run.status
      assert run.finished_at
    end
  end

  test 'espera no fim do caminho conclui depois do tempo' do
    flow = build_flow('s1' => email('s1', 's2'), 's2' => { type: 'delay', amount: 2, unit: 'hours', next: nil })
    run = advance(start(flow))
    assert run.active?
    assert_nil run.current_step_id
    travel 3.hours do
      assert_equal 'completed', advance(run).status
    end
  end

  test 'divisão por abertura segue o ramo certo' do
    flow = build_flow('s1' => email('s1', 's2'), 's2' => { type: 'delay', amount: 1, unit: 'days', next: 's3' },
                      's3' => { type: 'split', condition: { kind: 'opened_email' }, yes: 's4', no: 's5' },
                      's4' => email('s4', nil), 's5' => email('s5', nil))
    run = advance(start(flow))
    delivery = run.deliveries.first
    EmailEvent.create!(client: @client, source: 'flow', flow_delivery: delivery, event_type: 'open', ses_message_id: 'm1',
                       occurred_at: Time.current)
    travel 1.day + 1.minute do
      advance(run)
    end
    assert_equal %w[s1 s4], FakeSender.calls
  end

  test 'divisão por segmento usa quem está no segmento' do
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    SegmentMembership.create!(segment:, customer: @customer)
    flow = build_flow('s1' => { type: 'split', condition: { kind: 'in_segment', segment_id: segment.id }, yes: 's2', no: 's3' },
                      's2' => email('s2', nil), 's3' => email('s3', nil))
    advance(start(flow))
    assert_equal %w[s2], FakeSender.calls
  end

  test 'divisão pelo carrinho olha o valor do checkout' do
    checkout = @client.abandoned_checkouts.create!(shopify_checkout_id: 'c1', email: 'ana@example.com', total_price: 150,
                                                   line_items: [{ 'title' => 'Vestido Linho' }])
    flow = build_flow('s1' => { type: 'trigger_split', condition: { kind: 'cart_total_gte', value: '200' }, yes: 's2', no: 's3' },
                      's2' => { type: 'trigger_split', condition: { kind: 'cart_has_product', value: 'linho' }, yes: 's4', no: nil },
                      's3' => { type: 'trigger_split', condition: { kind: 'cart_has_product', value: 'linho' }, yes: 's4', no: nil },
                      's4' => email('s4', nil))
    advance(start(flow, abandoned_checkout: checkout))
    assert_equal %w[s4], FakeSender.calls
  end

  test 'quem comprou depois de entrar sai antes do próximo envio' do
    flow = build_flow('s1' => email('s1', 's2'), 's2' => { type: 'delay', amount: 1, unit: 'days', next: 's3' },
                      's3' => email('s3', nil))
    run = advance(start(flow))
    Order.create!(client: @client, customer: @customer, shopify_order_id: 'o1', shopify_creation_date: 1.hour.from_now)
    travel 1.day + 1.minute do
      run = advance(run)
    end
    assert_equal %w[s1], FakeSender.calls
    assert_equal ['exited', 'Comprou'], [run.status, run.exit_reason]
  end

  test 'pedido cancelado ou de antes de entrar não tira do funil' do
    Order.create!(client: @client, customer: @customer, shopify_order_id: 'o0', shopify_creation_date: 1.day.ago)
    Order.create!(client: @client, customer: @customer, shopify_order_id: 'o2', shopify_creation_date: 1.minute.from_now,
                  cancelled_at: 2.minutes.from_now)
    flow = build_flow('s1' => { type: 'delay', amount: 1, unit: 'hours', next: 's2' }, 's2' => email('s2', nil))
    run = advance(start(flow))
    travel 2.hours do
      advance(run)
    end
    assert_equal %w[s2], FakeSender.calls
  end

  test 'carrinho recuperado tira do funil mesmo sem cadastro' do
    checkout = @client.abandoned_checkouts.create!(shopify_checkout_id: 'c2', email: 'novo@example.com')
    flow = build_flow('s1' => { type: 'delay', amount: 1, unit: 'hours', next: 's2' }, 's2' => email('s2', nil))
    run = advance(start(flow, customer_profile: nil, email: 'novo@example.com', abandoned_checkout: checkout))
    checkout.update!(completed_at: Time.current)
    travel 2.hours do
      run = advance(run)
    end
    assert_equal 'exited', run.status
    assert_empty FakeSender.calls
  end

  test 'sem sair ao comprar, segue mesmo quem comprou' do
    flow = build_flow({ 's1' => { type: 'delay', amount: 1, unit: 'hours', next: 's2' }, 's2' => email('s2', nil) },
                      exit_on_purchase: false)
    run = advance(start(flow))
    Order.create!(client: @client, customer: @customer, shopify_order_id: 'o3', shopify_creation_date: 1.minute.from_now)
    travel 2.hours do
      advance(run)
    end
    assert_equal %w[s2], FakeSender.calls
  end

  test 'falha temporária não avança' do
    retry_sender = Class.new(FakeSender) do
      def deliver = [:retry, Time.current + 1.hour]
    end
    flow = build_flow('s1' => email('s1', nil))
    run = advance(start(flow), sender: retry_sender)
    assert_equal 's1', run.current_step_id
    assert_in_delta 1.hour.from_now, run.next_run_at, 5
    assert run.active?
  end

  test 'passo apagado com gente parada nele tira do funil' do
    flow = build_flow('s1' => email('s1', nil))
    run = start(flow, current_step_id: 's9')
    run = advance(run)
    assert_equal ['exited', 'Passo removido do funil'], [run.status, run.exit_reason]
  end

  test 'passo apagado no editor leva quem estava nele para o passo seguinte' do
    flow = build_flow('s1' => email('s1', nil))
    flow.update_columns(definition: flow.definition.merge('removed' => { 's9' => 's8', 's8' => 's1' }))
    run = advance(start(flow, current_step_id: 's9'))
    assert_equal %w[s1], FakeSender.calls
    assert_equal 'completed', run.status
  end

  test 'passo apagado que era o último conclui' do
    flow = build_flow('s1' => email('s1', nil))
    flow.update_columns(definition: flow.definition.merge('removed' => { 's9' => nil }))
    run = advance(start(flow, current_step_id: 's9'))
    assert_equal 'completed', run.status
  end

  test 'funil pausado não anda' do
    flow = build_flow('s1' => email('s1', nil))
    flow.update_columns(status: 'paused')
    run = advance(start(flow))
    assert_empty FakeSender.calls
    assert run.active?
  end

  test 'run que ainda não chegou a hora não anda' do
    flow = build_flow('s1' => email('s1', nil))
    run = advance(start(flow, next_run_at: 1.hour.from_now))
    assert_empty FakeSender.calls
  end

  test 'grava por onde passou' do
    flow = build_flow('s1' => email('s1', 's2'), 's2' => email('s2', nil))
    run = advance(start(flow))
    assert_equal %w[s1 s2], run.path.map { |p| p['step_id'] }
  end

  test 'o tick enfileira só as runs vencidas de funis ativos' do
    flow = build_flow('s1' => email('s1', nil))
    due = start(flow)
    start(flow, customer_profile: nil, email: 'b@example.com', next_run_at: 1.hour.from_now)
    paused = build_flow('s1' => email('s1', nil))
    paused.update_columns(status: 'paused')
    start(paused)

    assert_enqueued_with(job: Flows::AdvanceJob, args: [due.id]) { Flows::TickJob.perform_now }
    assert_equal 1, enqueued_jobs.count { |j| j['job_class'] == 'Flows::AdvanceJob' }
  end
end
