require_relative '../../busca_frete_test_helper'

class BuscaFrete::ScheduledJobsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test 'reset agenda sync só de quem passou do fim do ciclo' do
    vencido = bf_client(cycle_ends_at: 1.hour.ago)
    bf_client(cycle_ends_at: 5.days.from_now)
    bf_client(status: 'uninstalled', cycle_ends_at: 1.hour.ago)
    assert_enqueued_jobs(1, only: BuscaFrete::BillingSyncJob) { BuscaFrete::QuotaResetJob.perform_now }
    assert_enqueued_with(job: BuscaFrete::BillingSyncJob, args: [vencido.id])
  end

  test 'retenção apaga tentativas com mais de 12 meses' do
    client = bf_client
    old = client.quote_attempts.create!(origin: 'product', outcome: 'success', created_at: 13.months.ago)
    recent = client.quote_attempts.create!(origin: 'product', outcome: 'success')
    BuscaFrete::RetentionJob.perform_now
    assert_not BuscaFrete::QuoteAttempt.exists?(old.id)
    assert BuscaFrete::QuoteAttempt.exists?(recent.id)
  end
end
