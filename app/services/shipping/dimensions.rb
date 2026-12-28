module Shipping
  # Medidas da embalagem de cada produto, dos metafields escolhidos no painel. Sem medida (ou com a Shopify lenta),
  # valem as medidas padrão da configuração.
  class Dimensions
    TTL = 1.hour
    DEADLINE = 1.5
    TO_CM = { 'MILLIMETERS' => BigDecimal('0.1'), 'CENTIMETERS' => 1, 'METERS' => 100, 'INCHES' => BigDecimal('2.54'), 'FEET' => BigDecimal('30.48') }.freeze

    def initialize(setting)
      @setting = setting
      @keys = { 'length' => setting.length_metafield, 'width' => setting.width_metafield, 'height' => setting.height_metafield }
    end

    def fetch(product_ids)
      ids = product_ids.uniq
      found = ids.index_with { |id| BuscaFrete.cache.read(cache_key(id)) }.compact
      missing = ids - found.keys
      return found if missing.empty?

      thread = Thread.new { ActiveRecord::Base.connection_pool.with_connection { load(missing) } }
      found.merge(thread.join(DEADLINE)&.value || {})
    end

    # "12", "12,5" ou {"value":12.0,"unit":"CENTIMETERS"} em centímetros.
    def self.to_cm(raw)
      return if raw.blank?

      parsed = JSON.parse(raw) if raw.start_with?('{')
      number = BigDecimal((parsed ? parsed['value'] : raw).to_s.tr(',', '.'), exception: false)
      number && (number * (parsed ? TO_CM.fetch(parsed['unit'].to_s.upcase, 1) : 1)).to_s('F')
    rescue JSON::ParserError
      nil
    end

    private

    def load(ids)
      nodes = Shopify::Client.new(@setting.client).query(query, variables: { ids: ids.map { |id| "gid://shopify/Product/#{id}" } })['nodes']
      Array(nodes).compact.to_h do |node|
        id = node['id'].to_s.split('/').last
        dims = @keys.keys.index_with { |key| self.class.to_cm(node.dig(key, 'value')) }
        BuscaFrete.cache.write(cache_key(id), dims, expires_in: TTL)
        [id, dims]
      end
    rescue StandardError => e
      Rails.logger.warn("[Frete] medidas indisponíveis, cliente #{@setting.client_id}: #{e.class}")
      {}
    end

    # As chaves são validadas em ShippingSetting::METAFIELD antes de entrar na consulta.
    def query
      fields = @keys.map do |name, path|
        namespace, key = path.split('.')
        %(#{name}: metafield(namespace: "#{namespace}", key: "#{key}") { value })
      end
      "query($ids: [ID!]!) { nodes(ids: $ids) { ... on Product { id #{fields.join(' ')} } } }"
    end

    def cache_key(id) = "frete_dims:#{@setting.client_id}:#{@keys.values.join(',')}:#{id}"
  end
end
