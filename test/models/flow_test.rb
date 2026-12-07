require 'test_helper'
require_relative '../support/flow_test_helper'

class FlowTest < ActiveSupport::TestCase
  include FlowTestHelper

  setup do
    @client = flow_client
    @email = flow_email_template(@client)
    @valid = flow_definition('s1' => { type: 'email', email_template_id: @email.id, next: nil })
  end

  test 'nasce como rascunho e valida o gatilho' do
    flow = flow_record(@client)
    assert_equal 'draft', flow.status
    assert_not @client.flows.new(name: 'x', trigger_type: 'outro').valid?
    assert_not @client.flows.new(name: '', trigger_type: 'checkout_abandoned').valid?
  end

  test 'funil de segmento só usa segmento da loja e precisa dele para ligar' do
    flow = @client.flows.create!(name: 'Seg', trigger_type: 'segment_entered', definition: @valid)
    other_segment = flow_client.segments.create!(name: 'Outro', kind: 'static')
    flow.trigger_config = { 'segment_id' => other_segment.id }
    assert_not flow.valid?
    flow.trigger_config = {}
    assert_not flow.activate!
    assert_includes flow.definition_errors, { step_id: 'trigger', message: 'Escolha o segmento que dispara o funil' }
    flow.trigger_config = { 'segment_id' => @client.segments.create!(name: 'VIP', kind: 'static').id }
    assert flow.activate!
  end

  test 'não liga com definição incompleta e expõe os erros por passo' do
    flow = flow_record(@client, definition: flow_definition('s1' => { type: 'email', next: nil }))
    assert_not flow.activate!
    assert_equal 'draft', flow.reload.status
    assert_includes flow.definition_errors, { step_id: 's1', message: 'Escolha o modelo de e-mail' }
  end

  test 'liga, grava a ativação e pausa' do
    flow = flow_record(@client, definition: @valid)
    assert flow.activate!
    assert_equal 'live', flow.reload.status
    assert_in_delta Time.current, flow.activated_at, 5
    flow.pause!
    assert_equal 'paused', flow.reload.status
  end

  test 'ao ligar um funil de segmento grava quem já está nele sem inscrever' do
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    customer = Customer.create!(name: 'Ana', email: 'ana@example.com')
    profile = CustomerProfile.create!(client: @client, customer:, email: 'ana@example.com', refreshed_at: Time.current)
    SegmentMembership.create!(segment:, customer:)
    flow = flow_record(@client, trigger_type: 'segment_entered', trigger_config: { 'segment_id' => segment.id }, definition: @valid)

    assert flow.activate!
    assert_equal [profile.id], flow.segment_members.pluck(:customer_profile_id)
    assert_equal 0, flow.runs.count
  end

  test 'incluir quem já está no segmento não grava a foto' do
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    customer = Customer.create!(name: 'Ana', email: 'ana@example.com')
    CustomerProfile.create!(client: @client, customer:, email: 'ana@example.com', refreshed_at: Time.current)
    SegmentMembership.create!(segment:, customer:)
    flow = flow_record(@client, trigger_type: 'segment_entered', trigger_config: { 'segment_id' => segment.id }, definition: @valid)

    assert flow.activate!(include_existing: true)
    assert_equal 0, flow.segment_members.count
  end

  test 'religar depois de pausado não refaz a ativação' do
    flow = flow_record(@client, definition: @valid)
    flow.activate!
    activated = flow.activated_at
    flow.pause!
    travel 1.hour do
      flow.activate!
      assert_equal activated.to_i, flow.reload.activated_at.to_i
    end
  end

  test 'o gatilho não muda depois de ligado' do
    flow = flow_record(@client, definition: @valid)
    flow.activate!
    flow.pause!
    flow.trigger_type = 'segment_entered'
    assert_not flow.valid?
    assert_includes flow.errors.full_messages, 'O gatilho não muda depois que o funil foi ligado'
  end

  test 'duplica como rascunho' do
    flow = flow_record(@client, definition: @valid)
    flow.activate!
    copy = flow.duplicate!
    assert_equal 'Cópia de Carrinho', copy.name
    assert_equal 'draft', copy.status
    assert_equal flow.definition, copy.definition
    assert_nil copy.activated_at
  end

  test 'cria a partir dos modelos prontos' do
    Flow::PRESETS.each_key do |key|
      flow = Flow.from_preset(@client, key)
      assert flow.persisted?, key
      assert_empty Flows::Definition.new(flow.definition).errors(@client, trigger_type: flow.trigger_type, strict: false), key
    end
  end
end
