module Nuvemshop
  # Um aviso da loja (pedido, cliente ou produto criado/alterado): busca o registro na API e grava.
  # A Nuvemshop pode repetir ou trocar a ordem dos avisos; o Importer grava de forma idempotente.
  class WebhookJob < ApplicationJob
    queue_as :default

    def perform(client_id, event, resource_id)
      client = Client.find_by(id: client_id)
      return unless client

      resource, action = event.to_s.split('/', 2)
      return client.update!(nuvemshop_access_token: nil) if event == 'app/uninstalled'
      return unless client.nuvemshop_configured?

      importer = Importer.new(client)
      api = Api.for(client)

      case resource
      when 'order' then importer.import_order(api.get("orders/#{resource_id}"))
      when 'customer' then importer.import_customer(api.get("customers/#{resource_id}")) unless action == 'deleted'
      when 'product'
        action == 'deleted' ? importer.remove_product(resource_id) : importer.import_product(api.get("products/#{resource_id}"))
      end
    end
  end
end
