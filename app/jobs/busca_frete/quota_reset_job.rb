module BuscaFrete
  # De hora em hora: quem passou do fim do ciclo é sincronizado com a Shopify
  # (renovação zera a cota; assinatura cancelada congela).
  class QuotaResetJob < ApplicationJob
    queue_as :default

    def perform
      Client.where(status: %w[active quota_exceeded]).where('cycle_ends_at < ?', Time.current)
            .find_each { BillingSyncJob.perform_later(_1.id) }
    end
  end
end
