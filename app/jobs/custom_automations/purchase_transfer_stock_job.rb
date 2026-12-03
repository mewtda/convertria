module CustomAutomations
  # Relê o estoque no Tiny e na Shopify depois da entrada, para mostrar se a Shopify acompanhou. Só leitura.
  class PurchaseTransferStockJob < ApplicationJob
    queue_as :default

    CHECKS = [1.minute, 5.minutes, 15.minutes].freeze

    def self.schedule(transfer) = CHECKS.each { |wait| set(wait:).perform_later(transfer.id) }

    def perform(transfer_id)
      transfer = TinyTransfer.find(transfer_id)
      transfer.update!(stock_after: PurchaseTransfer.new(transfer).stock_snapshot, stock_checked_at: Time.current)
    end
  end
end
