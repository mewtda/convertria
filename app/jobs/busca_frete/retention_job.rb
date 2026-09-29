module BuscaFrete
  class RetentionJob < ApplicationJob
    queue_as :default

    # As linhas de busca_frete_quote_attempt_providers saem junto (ON DELETE CASCADE).
    def perform
      QuoteAttempt.where('created_at < ?', 12.months.ago).in_batches(of: 5_000).delete_all
    end
  end
end
