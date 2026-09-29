module BuscaFrete
  class ShopifyGraphql
    class Error < StandardError; end

    TIMEOUT = 15

    def initialize(client)
      @client = client
    end

    def query(query, variables = {})
      response = HTTParty.post(
        "https://#{@client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json",
        headers: { 'X-Shopify-Access-Token' => @client.access_token.to_s, 'Content-Type' => 'application/json' },
        body: { query: query, variables: variables }.to_json,
        timeout: TIMEOUT
      )
      raise Error, "Admin API HTTP #{response.code}" unless response.success?

      body = response.parsed_response
      raise Error, Array(body['errors']).to_json if body['errors'].present?

      body['data']
    rescue Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED => e
      raise Error, "Admin API indisponível: #{e.class}"
    end
  end
end
