module CustomAutomations
  # Passa um pedido da Belvedere para o Tiny da 02, já reservado (TinyStoreOrder#claim!).
  class StoreOrderJob < ApplicationJob
    queue_as :default
    sidekiq_options retry: false if respond_to?(:sidekiq_options)

    def perform(order_id)
      StoreOrder.new(TinyStoreOrder.find(order_id)).run
    end
  end
end
