require_relative '../../busca_frete_test_helper'

class BuscaFrete::QuotaTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test 'consome uma cotação' do
    client = bf_client(quota_limit: 10, quotes_used: 0)
    assert BuscaFrete::Quota.consume!(client)
    assert_equal 1, client.reload.quotes_used
  end

  test 'última cotação esgota a cota e pede alerta' do
    client = bf_client(quota_limit: 10, quotes_used: 9)
    assert_enqueued_with(job: BuscaFrete::UsageAlertJob) { assert BuscaFrete::Quota.consume!(client) }
    assert_equal 'quota_exceeded', client.reload.status
  end

  test 'cota já esgotada não consome' do
    client = bf_client(quota_limit: 10, quotes_used: 10)
    assert_not BuscaFrete::Quota.consume!(client)
    assert_equal 10, client.reload.quotes_used
  end

  test 'cruzar 80% pede alerta uma vez' do
    client = bf_client(quota_limit: 10, quotes_used: 7)
    assert_enqueued_with(job: BuscaFrete::UsageAlertJob) { BuscaFrete::Quota.consume!(client) }
    client.update!(alert_80_sent_at: Time.current)
    assert_no_enqueued_jobs(only: BuscaFrete::UsageAlertJob) { BuscaFrete::Quota.consume!(client) }
  end
end
