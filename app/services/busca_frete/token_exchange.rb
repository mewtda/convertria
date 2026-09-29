module BuscaFrete
  # Tokens offline expirando (obrigatórios para apps públicos novos desde 2026-04-01):
  # access token de 60 min + refresh token de 90 dias.
  # https://shopify.dev/docs/apps/build/authentication-authorization/access-tokens/offline-access-tokens
  module TokenExchange
    class Error < StandardError; end

    module_function

    def call(shop:, id_token:)
      request(shop,
              grant_type: 'urn:ietf:params:oauth:grant-type:token-exchange',
              subject_token: id_token,
              subject_token_type: 'urn:ietf:params:oauth:token-type:id_token',
              requested_token_type: 'urn:shopify:params:oauth:token-type:offline-access-token',
              expiring: 1)
    end

    def refresh(shop:, refresh_token:)
      request(shop, grant_type: 'refresh_token', refresh_token: refresh_token)
    end

    def request(shop, **params)
      response = HTTParty.post(
        "https://#{shop}/admin/oauth/access_token",
        headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' },
        body: { client_id: BuscaFrete.api_key, client_secret: BuscaFrete.api_secret, **params }.to_json,
        timeout: 15
      )
      raise Error, "#{params[:grant_type]} falhou (HTTP #{response.code})" unless response.success?

      data = response.parsed_response
      {
        access_token: data['access_token'], scope: data['scope'], refresh_token: data['refresh_token'],
        access_token_expires_at: data['expires_in'] && Time.current + data['expires_in'].to_i,
        refresh_token_expires_at: data['refresh_token_expires_in'] && Time.current + data['refresh_token_expires_in'].to_i
      }
    end
  end
end
