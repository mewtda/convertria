module BuscaFrete
  # https://shopify.dev/docs/apps/build/authentication-authorization/access-tokens/token-exchange
  module TokenExchange
    class Error < StandardError; end

    module_function

    def call(shop:, id_token:)
      response = HTTParty.post(
        "https://#{shop}/admin/oauth/access_token",
        headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' },
        body: {
          client_id: BuscaFrete.api_key,
          client_secret: BuscaFrete.api_secret,
          grant_type: 'urn:ietf:params:oauth:grant-type:token-exchange',
          subject_token: id_token,
          subject_token_type: 'urn:ietf:params:oauth:token-type:id_token',
          requested_token_type: 'urn:shopify:params:oauth:token-type:offline-access-token'
        }.to_json,
        timeout: 15
      )
      raise Error, "token exchange falhou (HTTP #{response.code})" unless response.success?

      data = response.parsed_response
      { access_token: data['access_token'], scope: data['scope'] }
    end
  end
end
