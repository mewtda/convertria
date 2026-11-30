require 'test_helper'

class AutomationCartRecoveryTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    @template = @client.whatsapp_templates.create!(label: 'Carrinho', name: 'carrinho', body: 'Oi {{1}}', status: 'approved',
                                                   copy_code_button_index: 0)
  end

  def automation(**attrs)
    @client.automations.new(name: 'Recuperação', kind: 'cart_recovery', whatsapp_template: @template,
                            start_date: Date.current, no_end_date: true, send_delay_minutes: 60, active: true, **attrs)
  end

  test 'modelo com o botão Copiar código pede o cupom ligado' do
    record = automation(include_coupon: false)

    assert_not record.valid?
    assert_match 'Copiar código', record.errors[:whatsapp_template].join
  end

  test 'modelo com o botão Copiar código salva com o cupom ligado' do
    assert automation(include_coupon: true, coupon_code: 'FF10').valid?
  end
end
