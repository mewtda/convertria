module BuscaFrete
  class ShopifyGraphql
    class Error < StandardError; end

    TIMEOUT = 15

    def initialize(client)
      @client = client
    end

    def query(query, variables = {})
      response = post(query, variables, @client.fresh_access_token!)
      # Token revogado/expirado antes da hora: renova uma vez e tenta de novo.
      response = post(query, variables, @client.fresh_access_token!(force: true)) if response.code == 401 && @client.refresh_token.present?
      raise Error, "Admin API HTTP #{response.code}" unless response.success?

      body = response.parsed_response
      raise Error, Array(body['errors']).to_json if body['errors'].present?

      body['data']
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
      raise Error, "Admin API indisponível: #{e.class}"
    rescue TokenExchange::Error => e
      raise Error, "token da loja inválido: #{e.message}"
    end

    private

    def post(query, variables, token)
      HTTParty.post(
        "https://#{@client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json",
        headers: { 'X-Shopify-Access-Token' => token.to_s, 'Content-Type' => 'application/json' },
        body: { query: query, variables: variables }.to_json,
        timeout: TIMEOUT
      )
    end
  end
end
