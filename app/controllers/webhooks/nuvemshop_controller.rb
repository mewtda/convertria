module Webhooks
  # Avisos da Nuvemshop, assinados com HMAC-SHA256 do Client Secret (x-linkedstore-hmac-sha256).
  # Precisa responder em até 3 segundos: o trabalho vai para a fila.
  class NuvemshopController < ActionController::API
    MAX_BYTES = 256.kilobytes

    before_action :verify_signature

    # order/*, customer/*, product/*, app/uninstalled.
    def create
      client = store_client
      Nuvemshop::WebhookJob.perform_later(client.id, payload['event'].to_s, payload['id'].to_s) if client
      head :ok
    end

    # LGPD: a loja desinstalou o app e pede a remoção dos dados dela.
    def store_redact
      store_client&.update!(nuvemshop_access_token: nil)
      Rails.logger.warn "[Nuvemshop LGPD] store/redact da loja #{payload['store_id']}"
      head :ok
    end

    # LGPD: o consumidor pediu para apagar os dados dele.
    def customers_redact
      client = store_client
      customer_id = payload.dig('customer', 'id')
      if client && customer_id.present?
        Customer.where(client_id: client.id, shopify_customer_id: Nuvemshop::Importer.external_id(customer_id))
                .update_all(first_name: nil, last_name: nil, name: nil, email: nil, phone: nil,
                            default_address_name: nil, default_address_phone: nil, default_address_address1: nil,
                            default_address_address2: nil, default_address_zip: nil, addresses: [],
                            updated_at: Time.current)
      end
      Rails.logger.warn "[Nuvemshop LGPD] customers/redact da loja #{payload['store_id']}, cliente #{customer_id}"
      head :ok
    end

    # LGPD: o consumidor pediu uma cópia dos dados. Fica registrado para a Mewtda responder à loja.
    def customers_data_request
      Rails.logger.warn "[Nuvemshop LGPD] customers/data_request da loja #{payload['store_id']}, " \
                        "cliente #{payload.dig('customer', 'id')}, pedido #{payload.dig('data_request', 'id')}"
      head :ok
    end

    private

    def raw_body
      @raw_body ||= request.body.read(MAX_BYTES + 1).to_s
    end

    def payload
      @payload ||= JSON.parse(raw_body)
    rescue JSON::ParserError
      @payload = {}
    end

    def store_client
      Client.find_by(nuvemshop_store_id: payload['store_id'].to_s) if payload['store_id'].present?
    end

    def verify_signature
      return head :payload_too_large if raw_body.bytesize > MAX_BYTES

      signature = request.headers['x-linkedstore-hmac-sha256'] || request.headers['HTTP_X_LINKEDSTORE_HMAC_SHA256']
      head :unauthorized unless Nuvemshop::Oauth.valid_webhook?(raw_body, signature)
    end
  end
end
