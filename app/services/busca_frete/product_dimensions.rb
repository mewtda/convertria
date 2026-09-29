module BuscaFrete
  module ProductDimensions
    QUERY = <<~GQL.freeze
      query($ids: [ID!]!) {
        nodes(ids: $ids) {
          ... on Product {
            id
            length: metafield(namespace: "busca_frete", key: "length") { value }
            width: metafield(namespace: "busca_frete", key: "width") { value }
            height: metafield(namespace: "busca_frete", key: "height") { value }
          }
        }
      }
    GQL
    TTL = 1.hour
    KEYS = %w[length width height].freeze

    module_function

    def fetch(client, product_ids)
      result = {}
      missing = product_ids.uniq.reject do |id|
        cached = BuscaFrete.cache.read(cache_key(client, id))
        result[id] = cached if cached
        cached
      end
      return result if missing.empty?

      nodes = ShopifyGraphql.new(client).query(QUERY, ids: missing.map { "gid://shopify/Product/#{_1}" })['nodes']
      Array(nodes).compact.each do |node|
        id = node['id'].to_s.split('/').last
        dims = KEYS.to_h { [_1, node.dig(_1, 'value')] }
        result[id] = dims
        BuscaFrete.cache.write(cache_key(client, id), dims, expires_in: TTL)
      end
      result
    rescue ShopifyGraphql::Error => e
      Rails.logger.warn("[BuscaFrete] dimensões indisponíveis para #{client.shop_domain}: #{e.message}")
      result
    end

    def cache_key(client, id) = "dims:#{client.id}:#{id}"
  end
end
