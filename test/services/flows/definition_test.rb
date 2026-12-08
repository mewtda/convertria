require 'test_helper'
require_relative '../../support/flow_test_helper'

class Flows::DefinitionTest < ActiveSupport::TestCase
  include FlowTestHelper

  setup do
    @client = flow_client
    @email = flow_email_template(@client)
    @whatsapp = flow_whatsapp_template(@client)
  end

  def errors(steps, trigger: 'checkout_abandoned', strict: true, start: steps.keys.first)
    Flows::Definition.new(flow_definition(steps, start:)).errors(@client, trigger_type: trigger, strict:)
  end

  def messages(...) = errors(...).map { |e| e[:message] }

  test 'definição completa não tem erros' do
    steps = {
      s1: { type: 'delay', amount: 10, unit: 'days', next: 's2' },
      s2: { type: 'email', email_template_id: @email.id, next: 's3' },
      s3: { type: 'split', condition: { kind: 'opened_email' }, yes: 's4', no: nil },
      s4: { type: 'whatsapp', whatsapp_template_id: @whatsapp.id, next: nil }
    }
    assert_empty errors(steps)
  end

  test 'caminho que volta para trás é recusado' do
    steps = { s1: { type: 'email', email_template_id: @email.id, next: 's2' },
              s2: { type: 'delay', amount: 1, unit: 'days', next: 's1' } }
    assert_includes messages(steps), 'O funil tem um caminho que volta para um passo anterior'
  end

  test 'ligação para passo inexistente é recusada' do
    steps = { s1: { type: 'email', email_template_id: @email.id, next: 's9' } }
    assert_includes messages(steps), 'Um passo aponta para outro que não existe'
  end

  test 'e-mail sem modelo só é erro ao ligar' do
    steps = { s1: { type: 'email', next: nil }, s2: { type: 'whatsapp', whatsapp_template_id: @whatsapp.id, next: nil } }
    steps[:s1][:next] = 's2'
    assert_includes errors(steps), { step_id: 's1', message: 'Escolha o modelo de e-mail' }
    assert_empty errors(steps, strict: false)
  end

  test 'modelo de WhatsApp não aprovado é recusado ao ligar' do
    pending_template = flow_whatsapp_template(@client, label: 'Novo', status: 'pending')
    steps = { s1: { type: 'whatsapp', whatsapp_template_id: pending_template.id, next: nil } }
    assert_includes messages(steps), 'O modelo "Novo" não está aprovado pela Meta'
  end

  test 'modelo com Copiar código exige cupom no passo' do
    coupon_template = flow_whatsapp_template(@client, label: 'Cupom', copy_code_button_index: 1)
    steps = { s1: { type: 'whatsapp', whatsapp_template_id: coupon_template.id, next: nil } }
    assert_includes messages(steps), 'O modelo "Cupom" tem o botão Copiar código: preencha o cupom'
    steps[:s1][:coupon_code] = 'VOLTA10'
    assert_empty errors(steps)
  end

  test 'modelo de outra loja não vale' do
    other = flow_email_template(flow_client)
    steps = { s1: { type: 'email', email_template_id: other.id, next: nil } }
    assert_includes messages(steps), 'Escolha o modelo de e-mail'
  end

  test 'divisão pelo carrinho só existe no gatilho de checkout' do
    steps = { s1: { type: 'trigger_split', condition: { kind: 'cart_total_gte', value: 200 }, yes: 's2', no: nil },
              s2: { type: 'email', email_template_id: @email.id, next: nil } }
    assert_empty errors(steps)
    assert_includes messages(steps, trigger: 'segment_entered'), 'A divisão pelo carrinho só funciona no gatilho de checkout abandonado'
  end

  test 'precisa de pelo menos um envio para ligar' do
    steps = { s1: { type: 'delay', amount: 1, unit: 'days', next: nil } }
    assert_includes messages(steps), 'Adicione pelo menos um e-mail ou WhatsApp'
    assert_empty errors(steps, strict: false)
  end

  test 'espera fora do limite é recusada' do
    steps = { s1: { type: 'delay', amount: 0, unit: 'days', next: 's2' }, s2: { type: 'email', email_template_id: @email.id, next: nil } }
    assert_includes errors(steps, strict: false), { step_id: 's1', message: 'A espera precisa ser de 1 a 365' }
  end

  test 'passo de tipo desconhecido é recusado' do
    steps = { s1: { type: 'sms', next: nil } }
    assert_includes errors(steps, strict: false), { step_id: 's1', message: 'Tipo de passo desconhecido' }
  end

  test 'funil vazio é aceito como rascunho' do
    assert_empty Flows::Definition.new({}).errors(@client, trigger_type: 'checkout_abandoned', strict: false)
  end

  test 'guarda o mapa de passos apagados e descarta chaves desconhecidas' do
    clean = Flows::Definition.sanitize('start' => 's1', 'removed' => { 's9' => 's1', 's8' => nil, 'x' => { 'a' => 1 } },
                                       'steps' => { 's1' => { 'type' => 'email', 'next' => nil, 'hack' => 1 } })
    assert_equal({ 's9' => 's1', 's8' => nil }, clean['removed'])
    assert_equal({ 'type' => 'email', 'next' => nil }, clean['steps']['s1'])
  end

  test 'guarda o layout do quadro e as notas, limpando valores inválidos' do
    clean = Flows::Definition.sanitize(
      'start' => 's1', 'steps' => { 's1' => { 'type' => 'email', 'next' => nil } },
      'layout' => { 'direction' => 'LR', 'offsets' => { 's1' => { 'x' => 120.4, 'y' => '-30', 'z' => 1 }, 'bad' => 'x' }, 'hack' => 1 },
      'notes' => [
        { 'id' => 'n1', 'x' => 10, 'y' => 20, 'width' => 260, 'height' => 140, 'text' => 'Lembrar do cupom', 'color' => 'blue', 'x2' => 1 },
        { 'id' => 'n2', 'x' => 0, 'y' => 0, 'text' => 'a' * 5000, 'color' => 'roxo-neon', 'width' => 5, 'height' => 99_999 },
        'lixo'
      ]
    )
    assert_equal({ 'direction' => 'LR', 'offsets' => { 's1' => { 'x' => 120, 'y' => -30 } } }, clean['layout'])
    assert_equal 2, clean['notes'].size
    assert_equal({ 'id' => 'n1', 'x' => 10, 'y' => 20, 'width' => 260, 'height' => 140, 'text' => 'Lembrar do cupom', 'color' => 'blue' },
                 clean['notes'][0])
    assert_equal 2000, clean['notes'][1]['text'].size
    assert_equal 'yellow', clean['notes'][1]['color']
    assert_equal [120, 1200], clean['notes'][1].values_at('width', 'height')
  end

  test 'direção desconhecida vira vertical e um quadro só com notas é guardado' do
    clean = Flows::Definition.sanitize('layout' => { 'direction' => 'XX' }, 'notes' => [{ 'id' => 'n1', 'text' => 'oi' }])
    assert_equal 'TB', clean['layout']['direction']
    assert_equal 'oi', clean['notes'][0]['text']
    assert_empty Flows::Definition.new(clean).errors(@client, trigger_type: 'checkout_abandoned', strict: false)
  end

  test 'percorre os passos e conta os envios' do
    steps = { s1: { type: 'split', condition: { kind: 'opened_email' }, yes: 's2', no: 's3' },
              s2: { type: 'email', email_template_id: @email.id, next: nil },
              s3: { type: 'whatsapp', whatsapp_template_id: @whatsapp.id, next: nil } }
    definition = Flows::Definition.new(flow_definition(steps))
    assert_equal %w[s2 s3], definition.next_ids(definition.step('s1'))
    assert_equal 2, definition.sends.size
  end
end
