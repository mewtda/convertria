require 'test_helper'

class OrderConfirmations::SendJobTest < ActiveJob::TestCase
  setup do
    @client = Client.create!(name: 'Fernanda Farah', email: "l-#{SecureRandom.hex(4)}@example.com",
                             email_sending_domain: 'loja.com.br', ses_verification_status: 'verified',
                             whatsapp_cloud_phone_number_id: '1', whatsapp_cloud_business_account_id: '2',
                             whatsapp_cloud_access_token: 't')
    @template = @client.whatsapp_templates.create!(
      label: 'Pedido', name: 'pedido', body: 'Olá, {{1}}! Pedido {{2}} confirmado.', status: 'approved',
      unsupported_reason: Whatsapp::Cloud::TemplateComponents::EXTRA_VARIABLES
    )
    @automation = @client.automations.create!(
      name: 'Pedido', kind: 'order_confirmation', start_date: Date.current, no_end_date: true, active: true,
      order_confirmation_messages_attributes: [
        { channel: 'email', delay_minutes: 0, subject: OrderConfirmationMessage::DEFAULT_SUBJECT, body: OrderConfirmationMessage::DEFAULT_BODY },
        { channel: 'whatsapp', delay_minutes: 5, whatsapp_template_id: @template.id }
      ]
    )
  end

  def delivery(channel)
    message = @automation.order_confirmation_messages.find_by!(channel:)
    @client.order_confirmation_deliveries.create!(
      order_confirmation_message: message, channel:, shopify_order_id: '1', order_number: '#1001', first_name: '<b>Ana',
      email: 'ana@example.com', phone: '16992375432', confirmed_at: 1.minute.from_now, scheduled_at: Time.current
    )
  end

  class FakeSes
    attr_reader :params

    def send_email(params) = @params = params
  end

  class FakeApi
    attr_reader :calls

    def initialize(error = nil)
      @error = error
      @calls = []
    end

    def send_template(**args)
      raise @error if @error

      @calls << args
      'wamid.9'
    end
  end

  def send_whatsapp(record, api = FakeApi.new)
    Whatsapp::Cloud::Api.stub(:new, ->(_c) { api }) { OrderConfirmations::SendJob.perform_now(record.id) }
    api
  end

  test 'e-mail sai com o texto da loja, escapado, e só uma vez' do
    record = delivery('email')
    ses = FakeSes.new
    Aws::SESV2::Client.stub(:new, ses) { 2.times { OrderConfirmations::SendJob.perform_now(record.id) } }
    record.reload

    assert_equal 'sent', record.status
    assert_equal 'Seu pedido #1001 foi confirmado', ses.params[:content][:simple][:subject][:data]
    assert_includes record.body_sent, 'Obrigada por comprar na Fernanda Farah. Seu pedido #1001 foi confirmado e já está em separação.'
    html = ses.params[:content][:simple][:body][:html][:data]
    assert_includes html, '&lt;b&gt;Ana'
    assert_not_includes html, '<b>Ana'
    assert_equal 1, Billing::Usage.new(@client).today('email')
  end

  test 'e-mail na lista de recusa falha com o motivo' do
    EmailSuppression.unsubscribe!(@client, 'ana@example.com')
    record = delivery('email')
    OrderConfirmations::SendJob.perform_now(record.id)
    assert_equal 'failed', record.reload.status
  end

  test 'WhatsApp preenche nome e pedido, entra na fatura e recebe o status da Meta' do
    record = delivery('whatsapp')
    api = send_whatsapp(record)

    assert_equal ['<b>Ana', '#1001'], api.calls.sole[:body_params]
    assert_equal 1, Billing::Invoice.new(@client).order_confirmation_whatsapp_messages
    assert_equal 1, Billing::Usage.new(@client).daily_series('whatsapp', days: 2).values.last

    Whatsapp::Cloud::StatusWebhook.apply('id' => 'wamid.9', 'status' => 'read', 'timestamp' => Time.current.to_i.to_s)
    Whatsapp::Cloud::StatusWebhook.apply('id' => 'wamid.9', 'status' => 'delivered', 'timestamp' => Time.current.to_i.to_s)
    assert_equal 'read', record.reload.status
    assert record.delivered_at
  end

  test 'botão de novidades recebe o link próprio do envio' do
    @template.update!(button_url: 'https://link.loja.com.br/novidades/{{1}}', url_button_index: 0)
    record = delivery('whatsapp')
    assert_equal record.slug, send_whatsapp(record).calls.sole[:url_button_param]

    @template.update!(button_url: 'https://loja.com.br/outro/{{1}}')
    assert_not @template.order_confirmation_ready?
  end

  test 'Meta sem resposta mantém pendente; recusa marca falha' do
    record = delivery('whatsapp')
    send_whatsapp(record, FakeApi.new(Whatsapp::Cloud::Api::Error.new('Sem resposta')))
    assert_equal 'pending', record.reload.status
    send_whatsapp(record, FakeApi.new(Whatsapp::Cloud::Api::Blocked.new('Bloqueou', code: 131_050)))
    assert_equal 'failed', record.reload.status
  end

  test 'automação desligada não envia' do
    @automation.update!(active: false)
    assert_empty send_whatsapp(delivery('whatsapp')).calls
  end

  test 'abertura do e-mail pela SES atualiza o envio' do
    record = delivery('email')
    record.update!(status: 'sent', sent_at: Time.current)
    tags = { 'source' => ['order_confirmation'], 'client_id' => [@client.id.to_s], 'delivery_id' => [record.id.to_s] }
    Ses::EventRecorder.new('eventType' => 'Open', 'open' => { 'timestamp' => Time.current.iso8601 },
                           'mail' => { 'messageId' => 'm', 'tags' => tags }).call
    assert_equal 'read', record.reload.status
  end
end
