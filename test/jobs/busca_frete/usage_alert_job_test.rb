require_relative '../../busca_frete_test_helper'

class BuscaFrete::UsageAlertJobTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test 'marca 80% e envia e-mail quando habilitado' do
    client = bf_client(quota_limit: 10, quotes_used: 8, shop_email: 'dono@loja.com')
    ENV['BUSCA_FRETE_MAIL_ENABLED'] = 'true'
    assert_emails(1) { BuscaFrete::UsageAlertJob.perform_now(client.id) }
    assert client.reload.alert_80_sent_at
    assert_nil client.alert_100_sent_at
  ensure
    ENV.delete('BUSCA_FRETE_MAIL_ENABLED')
  end

  test '100% marca os dois e não envia e-mail se desabilitado' do
    client = bf_client(quota_limit: 10, quotes_used: 10, shop_email: 'dono@loja.com')
    assert_emails(0) { BuscaFrete::UsageAlertJob.perform_now(client.id) }
    assert client.reload.alert_100_sent_at
    assert client.alert_80_sent_at
  end
end
