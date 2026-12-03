require 'test_helper'

class OrderConfirmationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'Fernanda Farah', email: "l-#{SecureRandom.hex(4)}@example.com")
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
  end

  def template(attrs = {})
    @template ||= @client.whatsapp_templates.create!({ label: 'Pedido', body: 'Olá, {{1}}', status: 'approved' }.merge(attrs))
  end

  def save(messages, attrs = {})
    patch order_confirmation_automation_path, params: { tab: 'mensagens', automation: {
      name: 'Pedido', active: '0', start_date: Date.current, no_end_date: '1', order_confirmation_messages_attributes: messages
    }.merge(attrs) }
  end

  def automation = @client.automations.find_by(kind: 'order_confirmation')

  test 'abre com uma notificação de WhatsApp e o texto sugerido, desligada e sem salvar' do
    get edit_order_confirmation_automation_path

    assert_response :success
    assert_select '[data-oc-list] [data-oc-message]', 1
    assert_select '.oc-suggestion', /Obrigada por comprar na Fernanda Farah. Seu pedido \{\{2\}\} foi confirmado/
    assert_select '[data-oc-list] [data-oc-template]', 1
    assert_select 'input[type=checkbox][name="automation[active]"][checked]', 0
    assert_nil automation
  end

  test 'salva, edita e remove mensagens' do
    save({ '0' => { delay_minutes: 0, whatsapp_template_id: template.id },
           '1' => { delay_minutes: 30, channel: 'email', whatsapp_template_id: template.id } })
    assert_redirected_to edit_order_confirmation_automation_path(anchor: 'mensagens')
    first, second = automation.order_confirmation_messages.to_a
    assert_equal %w[whatsapp whatsapp], [first.channel, second.channel]

    save({ '0' => { id: first.id, delay_minutes: 15 }, '1' => { id: second.id, _destroy: 'true' } })
    assert_equal [15], automation.order_confirmation_messages.pluck(:delay_minutes)
  end

  test 'não ativa sem mensagem nem WhatsApp sem modelo' do
    save({}, active: '1')
    assert_response :unprocessable_entity
    save({ '0' => { delay_minutes: 0 } }, active: '1')
    assert_response :unprocessable_entity
    assert_nil automation
  end

  test 'mesmo desligada, exige um modelo aprovado na Meta' do
    save({ '0' => { delay_minutes: 1 } })
    assert_response :unprocessable_entity
    template(status: 'pending')
    save({ '0' => { delay_minutes: 1, whatsapp_template_id: template.id } })
    assert_response :unprocessable_entity
    assert_nil automation
  end

  test 'modelo pausado depois impede ativar, mas deixa desligar' do
    save({ '0' => { delay_minutes: 1, whatsapp_template_id: template.id } }, active: '1')
    assert automation.active?
    template.update!(status: 'paused')
    message = { '0' => { id: automation.order_confirmation_messages.first.id, delay_minutes: 1, whatsapp_template_id: template.id } }

    get edit_order_confirmation_automation_path
    assert_select '[data-oc-list] option[selected]', /não aprovado/
    save(message)
    assert_not automation.active?
    save(message, active: '1')
    assert_response :unprocessable_entity
    assert_not automation.active?
  end

  test 'não aceita modelo de outra loja' do
    other = Client.create!(name: 'Outra', email: "o-#{SecureRandom.hex(4)}@example.com")
    foreign = other.whatsapp_templates.create!(label: 'X', body: 'Oi', status: 'approved')
    save({ '0' => { delay_minutes: 0, whatsapp_template_id: foreign.id } })
    assert_response :unprocessable_entity
  end

  test 'relatório, planilha e reenvio' do
    save({ '0' => { delay_minutes: 0, whatsapp_template_id: template.id } })
    base = { order_confirmation_message: automation.order_confirmation_messages.first, channel: 'whatsapp', phone: '16992375432',
             confirmed_at: 1.hour.ago, scheduled_at: 1.hour.ago, total_price: 10 }
    failed = @client.order_confirmation_deliveries.create!(base.merge(shopify_order_id: '1', order_number: '#1', status: 'failed', error_message: 'Erro X'))
    sent = @client.order_confirmation_deliveries.create!(base.merge(shopify_order_id: '2', order_number: '#2', status: 'sent', sent_at: 30.minutes.ago))

    report = OrderConfirmations::Report.new(@client, from: 1.day.ago, to: Time.current)
    assert_equal({ total: 2, sent: 1, failed: 1, orders: 2, median_minutes: 30 }, report.summary.slice(:total, :sent, :failed, :orders, :median_minutes))

    get edit_order_confirmation_automation_path(status: 'failed', q: '#1')
    assert_response :success
    assert_select '[data-panel=envios] tbody tr', 1
    assert_match 'Erro X', response.body

    get export_order_confirmation_automation_path
    assert_equal Spreadsheets::Base::CONTENT_TYPE, response.media_type

    assert_enqueued_with(job: OrderConfirmations::SendJob, args: [failed.id, true]) { post resend_order_confirmation_automation_path(failed) }
    assert_no_enqueued_jobs(only: OrderConfirmations::SendJob) { post resend_order_confirmation_automation_path(sent) }

    get automations_path
    assert_match 'Notificação de pedido confirmado', response.body
  end
end
