module BuscaFrete
  class BillingSyncJob < ApplicationJob
    queue_as :default

    def perform(client_id)
      client = Client.find_by(id: client_id)
      return if client.nil? || client.status == 'uninstalled'

      Billing.sync!(client)
    end
  end
end
