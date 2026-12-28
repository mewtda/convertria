module Shipping
  # Apaga as cotações antigas para a tabela não crescer sem limite.
  class RetentionJob < ApplicationJob
    queue_as :default

    def perform = ShippingQuote.where(created_at: ...ShippingQuote::RETENTION.ago).in_batches(of: 5_000).delete_all
  end
end
