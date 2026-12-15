module Shopify
  # Token offline que expira (obrigatório para apps criados a partir de 01/12/2026): o access token vale 1 hora
  # e é renovado com o refresh token (90 dias), que também muda a cada renovação.
  #
  # Client#shopify_access_token chama refresh! sozinho quando o token está para vencer, então quem usa a API
  # não precisa saber disso. Lojas com o token antigo (sem refresh token) seguem como estão.
  #
  # Docs: shopify.dev/docs/apps/build/authentication-authorization/access-tokens/offline-access-tokens
  class AccessToken
    class Error < StandardError; end

    REFRESH_MARGIN = 5.minutes
    TOKEN_EXCHANGE = 'urn:ietf:params:oauth:grant-type:token-exchange'.freeze
    OFFLINE_TOKEN = 'urn:shopify:params:oauth:token-type:offline-access-token'.freeze

    # Fim do OAuth (ShopifyAuthController#callback): troca o code por um token que expira.
    def self.from_code!(client, shop:, code:)
      body = post(shop, client, code:, expiring: 1)
      store!(client, body, shop:)
    end

    # Renova um por vez por loja: o lock na linha do cliente evita duas renovações juntas (a segunda
    # invalidaria o refresh token que a primeira acabou de receber).
    def self.refresh!(client)
      client.with_lock do
        next if fresh?(client) || client.shopify_refresh_token.blank?

        body = post(client.shopify_shop_url, client,
                    grant_type: 'refresh_token', refresh_token: client.shopify_refresh_token)
        store!(client, body)
      end
    end

    # Converte o token antigo (que não expira) da loja num token que expira. A Shopify invalida o antigo.
    def self.migrate!(client)
      client.with_lock do
        next if client.shopify_refresh_token.present?

        body = post(client.shopify_shop_url, client,
                    grant_type: TOKEN_EXCHANGE, subject_token: client.read_attribute(:shopify_access_token),
                    subject_token_type: OFFLINE_TOKEN, requested_token_type: OFFLINE_TOKEN, expiring: 1)
        store!(client, body)
      end
    end

    def self.fresh?(client)
      client.shopify_token_expires_at.present? && client.shopify_token_expires_at > REFRESH_MARGIN.from_now
    end

    def self.post(shop, client, **params)
      response = HTTParty.post(
        "https://#{shop}/admin/oauth/access_token",
        body: params.merge(client_id: client.shopify_api_key, client_secret: client.shopify_api_secret),
        headers: { 'Accept' => 'application/json' }, timeout: 20
      )
      body = response.parsed_response
      return body if response.success? && body.is_a?(Hash) && body['access_token'].present?

      error = body.is_a?(Hash) ? body.values_at('error', 'error_description').compact.join(': ') : nil
      raise Error, "Shopify OAuth HTTP #{response.code}: #{error.presence || 'sem token na resposta'}"
    end

    # update_columns: só os campos do token, sem validações nem callbacks do cliente.
    def self.store!(client, body, shop: nil)
      now = Time.current
      attrs = {
        shopify_access_token: body['access_token'],
        shopify_refresh_token: body['refresh_token'],
        shopify_token_expires_at: body['expires_in'] && (now + body['expires_in'].to_i),
        shopify_refresh_token_expires_at: body['refresh_token_expires_in'] &&
                                          (now + body['refresh_token_expires_in'].to_i),
        updated_at: now
      }
      attrs[:shopify_shop_url] = shop if shop
      client.update_columns(attrs)
    end

    private_class_method :post, :store!
  end
end
