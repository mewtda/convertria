module CustomAutomations
  # Um passo da transferência, já reservado pelo clique (TinyTransfer#claim!).
  class PurchaseTransferJob < ApplicationJob
    queue_as :default
    sidekiq_options retry: false if respond_to?(:sidekiq_options)

    def perform(transfer_id, step)
      PurchaseTransfer.new(TinyTransfer.find(transfer_id)).run(step)
    end
  end
end
