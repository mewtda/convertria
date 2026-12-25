require 'test_helper'
require_relative '../../support/flow_test_helper'

class Flows::SendersTest < ActiveSupport::TestCase
  include FlowTestHelper

  class FakeApi
    attr_reader :calls

    def initialize(error: nil)
      @error = error
      @calls = []
    end

    def send_template(**args)
      raise @error if @error

      @calls << args
      'wamid.9'
    end
  end

  class FakeSes
    attr_reader :calls

    def initialize(result: true, error: nil)
      @result = result
      @error = error
      @calls = []
    end

    def call(**args)
      raise @error if @error

      @calls << args
      @result
    end
  end

  setup do
    @client = flow_client(ses_verification_status: 'verified', email_sending_domain: 'loja.com.br',
                          whatsapp_cloud_phone_number_id: '1', whatsapp_cloud_business_account_id: '2',
                          whatsapp_cloud_access_token: 't')
    @email_template = flow_email_template(@client)
    @wa_template = flow_whatsapp_template(@client, button_url: 'https://www.mewtda.com.br/carrinho/{{1}}')
    @checkout = @client.abandoned_checkouts.create!(shopify_checkout_id: SecureRandom.hex(6), email: 'ana@example.com',
                                                    phone: '+5516992375432', checkout_created_at: 2.hours.ago,
                                                    recovery_url: 'https://loja.com.br/checkouts/abc/recover')
    @flow = flow_record(@client, name: 'Carrinho', definition: flow_definition(
      's1' => { type: 'email', email_template_id: @email_template.id, next: 's2' },
      's2' => { type: 'whatsapp', whatsapp_template_id: @wa_template.id, coupon_code: 'VOLTA10', next: nil }
    ))
    @run = @flow.runs.create!(client: @client, abandoned_checkout: @checkout, email: 'ana@example.com',
                              phone: '+5516992375432', name: 'ana souza', current_step_id: 's1', entered_at: Time.current)
  end

  def send_email(ses = FakeSes.new)
    result = Ses::SendEmailService.stub(:new, ->(*) { ses }) { Flows::Senders::Email.new(@run, 's1').deliver }
    [result, ses]
  end

  def send_whatsapp(api = FakeApi.new, at: Time.zone.local(2026, 12, 7, 10))
    result = travel_to(at) do
      Whatsapp::Cloud::Api.stub(:new, ->(_client) { api }) { Flows::Senders::Whatsapp.new(@run, 's2').deliver }
    end
    [result, api]
  end

  test 'e-mail sai com nome, loja e link do carrinho, e fica registrado' do
    result, ses = send_email

    assert_equal :sent, result
    call = ses.calls.first
    assert_equal 'ana@example.com', call[:to]
    assert_equal 'Oi Ana', call[:subject]
    assert_equal 'flow', call[:tags][:source]
    delivery = @run.deliveries.find_by(step_id: 's1')
    assert_equal %w[sent email ana@example.com], [delivery.status, delivery.channel, delivery.email]
    assert_equal delivery.id, call[:tags][:delivery_id]
    assert_includes call[:html_body], "#{@client.cart_link_base}#{@checkout.slug}"
  end

  test 'o mesmo passo não sai duas vezes' do
    send_email
    result, ses = send_email
    assert_equal :sent, result
    assert_empty ses.calls
    assert_equal 1, @run.deliveries.count
  end

  test 'e-mail na lista de recusa fica bloqueado' do
    EmailSuppression.create!(client: @client, email: 'ana@example.com')
    result, ses = send_email
    assert_equal :blocked, result
    assert_empty ses.calls
    assert_equal 'blocked', @run.deliveries.first.status
  end

  test 'sem e-mail o passo é pulado' do
    @run.update!(email: nil)
    result, = send_email
    assert_equal :skipped, result
    assert_equal 'skipped', @run.deliveries.first.status
  end

  test 'domínio não verificado espera e tenta de novo, sem registrar' do
    @client.update!(ses_verification_status: 'pending')
    result, = send_email
    assert_equal :retry, result.first
    assert_operator result.last, :>, 50.minutes.from_now
    assert_equal 0, @run.deliveries.count
  end

  test 'limite de envio do SES espera um minuto' do
    result, = send_email(FakeSes.new(error: Aws::SESV2::Errors::TooManyRequestsException.new(nil, 'devagar')))
    assert_equal :retry, result.first
    assert_equal 0, @run.deliveries.count
  end

  test 'WhatsApp sai com o primeiro nome, o slug no botão e o cupom' do
    copy_template = flow_whatsapp_template(@client, button_url: 'https://www.mewtda.com.br/carrinho/{{1}}',
                                                    copy_code_button_index: 1)
    @flow.definition['steps']['s2']['whatsapp_template_id'] = copy_template.id
    @flow.save!
    result, api = send_whatsapp

    assert_equal :sent, result
    assert_equal({ to: '+5516992375432', name: copy_template.name, language: 'pt_BR', body_params: ['Ana'],
                   url_button_param: @checkout.slug, url_button_index: 0, copy_code: 'VOLTA10', copy_code_index: 1 },
                 api.calls.first)
    delivery = @run.deliveries.find_by(step_id: 's2')
    assert_equal %w[sent whatsapp wamid.9], [delivery.status, delivery.channel, delivery.provider_message_id]
    assert_equal 'VOLTA10', @checkout.reload.first_coupon_code
  end

  test 'WhatsApp de madrugada espera até as 8h' do
    result, api = send_whatsapp(at: Time.zone.local(2026, 12, 7, 23, 30))
    assert_equal [:retry, Time.zone.local(2026, 12, 8, 8)], result
    assert_empty api.calls
  end

  test 'WhatsApp antes das 8h espera até as 8h do mesmo dia' do
    result, = send_whatsapp(at: Time.zone.local(2026, 12, 7, 6))
    assert_equal [:retry, Time.zone.local(2026, 12, 7, 8)], result
  end

  test 'Meta com limite de envio tenta de novo sem registrar' do
    result, = send_whatsapp(FakeApi.new(error: Whatsapp::Cloud::Api::RateLimited.new('limite')))
    assert_equal :retry, result.first
    assert_equal 0, @run.deliveries.count
  end

  test 'número bloqueado fica registrado e não tenta de novo' do
    result, = send_whatsapp(FakeApi.new(error: Whatsapp::Cloud::Api::Blocked.new('número inválido')))
    assert_equal :blocked, result
    assert_equal 'número inválido', @run.deliveries.first.error
  end

  test 'sem telefone o WhatsApp é pulado' do
    @run.update!(phone: nil)
    result, = send_whatsapp
    assert_equal :skipped, result
  end

  test 'modelo com link de carrinho num funil sem carrinho falha com o motivo' do
    @run.update!(abandoned_checkout: nil)
    result, api = send_whatsapp
    assert_equal :failed, result
    assert_empty api.calls
    assert_match(/link do carrinho/, @run.deliveries.first.error)
  end

  test 'WhatsApp do funil conta no uso do dia' do
    send_whatsapp(at: Time.current.change(hour: 12))
    assert_equal 1, Billing::Usage.new(@client).count('whatsapp', Time.zone.today.all_day)
  end

  test 'e-mail do funil espera quando a reputação da loja está ruim' do
    ses = FakeSes.new
    result, = Ses::Reputation.stub(:new, ->(_client) { Struct.new(:pause_reason).new('spam') }) { send_email(ses) }

    assert_equal :retry, result.first
    assert_empty ses.calls
  end
end
