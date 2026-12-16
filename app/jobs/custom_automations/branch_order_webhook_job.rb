module CustomAutomations
  # Aviso do Tiny (Webhooks::TinyController): relê os pedidos da empresa e gera a compra dos que já foram enviados.
  class BranchOrderWebhookJob < ApplicationJob
    queue_as :default

    def perform(account_id, order_ids)
      account = TinyAccount.find_by(id: account_id)
      return unless account && Registry.routines_for(account.client).key?(BranchOrder::KIND)

      BranchOrder::Sync.new(account.client).sync_orders(account, Array(order_ids))
    end
  end
end
