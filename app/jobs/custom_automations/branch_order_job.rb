module CustomAutomations
  # Gera a ordem de compra de um pedido entre filiais, já reservado (TinyBranchOrder#claim!).
  class BranchOrderJob < ApplicationJob
    queue_as :default
    sidekiq_options retry: false if respond_to?(:sidekiq_options)

    def perform(order_id)
      BranchOrder.new(TinyBranchOrder.find(order_id)).run
    end
  end
end
