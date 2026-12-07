require 'test_helper'
require_relative '../../support/flow_test_helper'

class Flows::TriggersTest < ActiveSupport::TestCase
  include FlowTestHelper
  include ActiveJob::TestHelper

  setup do
    @client = flow_client(active: true)
    @template = flow_email_template(@client)
    @definition = flow_definition('s1' => { type: 'email', email_template_id: @template.id, next: nil })
  end

  def checkout_flow(attrs = {})
    flow = flow_record(@client, { definition: @definition }.merge(attrs))
    travel_to(2.days.ago) { flow.activate! }
    flow
  end

  def checkout(attrs = {})
    @client.abandoned_checkouts.create!({ shopify_checkout_id: SecureRandom.hex(4), email: 'ana@example.com',
                                          checkout_created_at: 2.hours.ago }.merge(attrs))
  end

  def profile(email, name: 'Ana Souza')
    customer = Customer.create!(name:, email:, client: @client, shopify_customer_id: SecureRandom.hex(6))
    CustomerProfile.create!(client: @client, customer:, email:, name:, refreshed_at: Time.current)
  end

  test 'checkout abandonado entra no funil com os dados do checkout e do cadastro' do
    flow = checkout_flow
    ana = profile('ana@example.com')
    abandoned = checkout(phone: '+5516992375432')

    Flows::CheckoutTrigger.new(flow).call
    run = flow.runs.sole
    assert_equal [abandoned, ana, 'ana@example.com', '+5516992375432', 'Ana Souza', 's1', 'active'],
                 [run.abandoned_checkout, run.customer_profile, run.email, run.phone, run.name, run.current_step_id, run.status]
    assert_in_delta Time.current, run.next_run_at, 5
  end

  test 'checkout de antes da ativação não entra' do
    flow = checkout_flow
    checkout(checkout_created_at: 3.days.ago)
    Flows::CheckoutTrigger.new(flow).call
    assert_equal 0, flow.runs.count
  end

  test 'checkout parado há mais de um dia além da espera não entra' do
    flow = flow_record(@client, definition: @definition)
    travel_to(10.days.ago) { flow.activate! }
    checkout(checkout_created_at: 26.hours.ago)
    recent = checkout(checkout_created_at: 3.hours.ago)
    Flows::CheckoutTrigger.new(flow).call
    assert_equal [recent.id], flow.runs.pluck(:abandoned_checkout_id)
  end

  test 'checkout só entra depois da espera do gatilho' do
    flow = checkout_flow(trigger_config: { 'wait_minutes' => 120 })
    checkout(checkout_created_at: 30.minutes.ago)
    Flows::CheckoutTrigger.new(flow).call
    assert_equal 0, flow.runs.count
    travel 2.hours do
      Flows::CheckoutTrigger.new(flow).call
    end
    assert_equal 1, flow.runs.count
  end

  test 'o mesmo checkout não entra duas vezes, nem depois de concluir' do
    flow = checkout_flow
    checkout
    Flows::CheckoutTrigger.new(flow).call
    flow.runs.sole.finish!('completed')
    Flows::CheckoutTrigger.new(flow).call
    assert_equal 1, flow.runs.count
  end

  test 'quem já está no funil não entra com outro checkout' do
    flow = checkout_flow
    checkout
    Flows::CheckoutTrigger.new(flow).call
    checkout(shopify_checkout_id: 'segundo')
    Flows::CheckoutTrigger.new(flow).call
    assert_equal 1, flow.runs.count
  end

  test 'checkout recuperado ou sem contato não entra' do
    flow = checkout_flow
    checkout(completed_at: Time.current)
    checkout(email: nil, phone: nil)
    Flows::CheckoutTrigger.new(flow).call
    assert_equal 0, flow.runs.count
  end

  test 'modo teste só deixa entrar o e-mail ou telefone de teste' do
    flow = checkout_flow(test_email: 'teste@loja.com', test_phone: '(16) 99237-5432')
    checkout
    checkout(email: 'TESTE@loja.com')
    checkout(email: nil, phone: '+5516992375432')
    Flows::CheckoutTrigger.new(flow).call
    assert_equal ['teste@loja.com', nil], flow.runs.order(:id).pluck(:email)
    assert_equal 2, flow.runs.count
  end

  test 'segmento: quem já estava ao ligar não entra, quem entra depois entra uma vez' do
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    old = profile('velha@example.com')
    SegmentMembership.create!(segment:, customer: old.customer)
    flow = flow_record(@client, trigger_type: 'segment_entered', trigger_config: { 'segment_id' => segment.id }, definition: @definition)
    flow.activate!

    novo = profile('nova@example.com', name: 'Bia')
    SegmentMembership.create!(segment:, customer: novo.customer)
    2.times { Flows::SegmentTrigger.new(flow).call }

    assert_equal [novo.id], flow.runs.pluck(:customer_profile_id)
    assert_equal %w[nova@example.com Bia], flow.runs.sole.slice(:email, :name).values
  end

  test 'segmento com incluir quem já está inscreve todo mundo' do
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    old = profile('velha@example.com')
    SegmentMembership.create!(segment:, customer: old.customer)
    flow = flow_record(@client, trigger_type: 'segment_entered', trigger_config: { 'segment_id' => segment.id }, definition: @definition)
    flow.activate!(include_existing: true)
    Flows::SegmentTrigger.new(flow).call
    assert_equal [old.id], flow.runs.pluck(:customer_profile_id)
  end

  test 'o job de inscrição só olha funis ativos e o segmento a cada 15 minutos' do
    flow = checkout_flow
    checkout
    paused = checkout_flow
    paused.pause!
    Flows::EnrollJob.perform_now
    assert_equal 1, flow.runs.count
    assert_equal 0, paused.runs.count

    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    seg_flow = flow_record(@client, trigger_type: 'segment_entered', trigger_config: { 'segment_id' => segment.id }, definition: @definition)
    seg_flow.activate!
    Flows::EnrollJob.perform_now
    novo = profile('nova@example.com')
    SegmentMembership.create!(segment:, customer: novo.customer)
    travel 5.minutes do
      Flows::EnrollJob.perform_now
      assert_equal 0, seg_flow.runs.count
    end
    travel 16.minutes do
      Flows::EnrollJob.perform_now
      assert_equal 1, seg_flow.runs.count
    end
  end
end
