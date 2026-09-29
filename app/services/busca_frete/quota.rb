module BuscaFrete
  module Quota
    module_function

    # Consome 1 cotação de forma atômica. false = cota já tinha acabado.
    def consume!(client)
      updated = Client.where(id: client.id).where('quotes_used < quota_limit')
                      .update_all(['quotes_used = quotes_used + 1, updated_at = ?', Time.current])
      client.reload
      client.update!(status: 'quota_exceeded') if client.quotes_used >= client.quota_limit && client.status == 'active'
      UsageAlertJob.perform_later(client.id) if alert_due?(client)
      updated == 1
    end

    def alert_due?(client)
      pct = client.usage_percent
      (pct >= 80 && client.alert_80_sent_at.nil?) || (pct >= 100 && client.alert_100_sent_at.nil?)
    end
  end
end
