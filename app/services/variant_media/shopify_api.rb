module VariantMedia
  # O que os módulos "Imagens por variação" e "Variantes na coleção" leem e gravam na Shopify da loja.
  # Nada fica no banco: as escolhas moram em metafields (namespace convertria), que o tema lê direto no Liquid.
  #   produto  imagens_variacao         { "opcao" => "Cor", "valores" => { "AZUL" => [id da mídia, ...] } }
  #            "outras" => { "Tamanho" => { "36" => [id, ...] } } quando as fotos também mudam por outra opção
  #   loja     imagens_variacao_config  Settings::IMAGES
  #   loja     imagens_variacao_historico  { "itens" => [últimos preenchimentos em massa] }
  #   loja     variantes_colecao        Settings::COLLECTION
  class ShopifyApi
    class Error < StandardError; end

    NAMESPACE = 'convertria'.freeze
    PRODUCT_KEY = 'imagens_variacao'.freeze
    PAGE_SIZE = 20

    def initialize(client, gql: nil)
      @client = client
      @gql = gql
    end

    def products(search: nil, after: nil, first: PAGE_SIZE)
      page = query(<<~GQL, { q: search.presence, after: after.presence, first: })['products']
        query($q: String, $after: String, $first: Int!) {
          products(first: $first, after: $after, query: $q, sortKey: TITLE) {
            pageInfo { hasNextPage endCursor }
            nodes {
              id title status updatedAt onlineStorePreviewUrl
              variantsCount { count }
              mediaCount { count }
              featuredMedia { preview { image { url } } }
              options { name optionValues { name } }
              metafield(namespace: "convertria", key: "imagens_variacao") { value }
            }
          }
        }
      GQL
      rows = page['nodes'].map do |p|
        assignment = parse(p.dig('metafield', 'value'))
        { id: legacy_id(p['id']), title: p['title'], status: p['status'], media: p.dig('mediaCount', 'count').to_i,
          image: p.dig('featuredMedia', 'preview', 'image', 'url'), options: options(p),
          variants: p.dig('variantsCount', 'count').to_i, updated_at: p['updatedAt'], url: p['onlineStorePreviewUrl'],
          configured: assignment.present?, missing: missing_values(p, assignment) }
      end
      { products: rows, next: page.dig('pageInfo', 'hasNextPage') ? page.dig('pageInfo', 'endCursor') : nil }
    end

    # Produto com as fotos na ordem da Shopify e a primeira foto de cada variante.
    def product(product_id)
      data = nil
      variants = []
      after = nil
      loop do
        page = query(PRODUCT_QUERY, { id: gid('Product', product_id), after: })['product'] or raise Error, 'Produto não encontrado na Shopify.'
        data ||= page
        variants.concat(page.dig('variants', 'nodes'))
        break unless page.dig('variants', 'pageInfo', 'hasNextPage')

        after = page.dig('variants', 'pageInfo', 'endCursor')
      end

      { id: legacy_id(data['id']), title: data['title'], url: data['onlineStorePreviewUrl'], options: options(data),
        media: data.dig('media', 'nodes').map do |m|
          { id: legacy_id(m['id']), alt: m['alt'].to_s, type: m['mediaContentType'], url: m.dig('preview', 'image', 'url') }
        end,
        variants: variants.map do |v|
          media = v.dig('media', 'nodes', 0, 'id')
          { sku: v['sku'], options: v['selectedOptions'].to_h { |o| [o['name'], o['value']] }, media_id: media && legacy_id(media) }
        end,
        assignment: parse(data.dig('metafield', 'value')) }
    end

    def save_assignment(product_id, assignment)
      set_metafield(gid('Product', product_id), PRODUCT_KEY, assignment)
    end

    def clear_assignment(product_id)
      mutate(<<~GQL, { metafields: [{ ownerId: gid('Product', product_id), namespace: NAMESPACE, key: PRODUCT_KEY }] }, 'metafieldsDelete')
        mutation($metafields: [MetafieldIdentifierInput!]!) { metafieldsDelete(metafields: $metafields) { userErrors { field message } } }
      GQL
    end

    def shop_setting(key)
      parse(query(<<~GQL, { key: }).dig('shop', 'metafield', 'value'))
        query($key: String!) { shop { metafield(namespace: "convertria", key: $key) { value } } }
      GQL
    end

    def save_shop_setting(key, value)
      set_metafield(query('{ shop { id } }').dig('shop', 'id'), key, value)
    end

    def collections
      rows = []
      after = nil
      loop do
        page = query(<<~GQL, { after: })['collections']
          query($after: String) {
            collections(first: 100, after: $after, sortKey: TITLE) {
              pageInfo { hasNextPage endCursor }
              nodes { title handle productsCount { count } }
            }
          }
        GQL
        rows.concat(page['nodes'].map { |c| { title: c['title'], handle: c['handle'], products: c.dig('productsCount', 'count').to_i } })
        break unless page.dig('pageInfo', 'hasNextPage')

        after = page.dig('pageInfo', 'endCursor')
      end
      rows
    end

    PRODUCT_QUERY = <<~GQL.freeze
      query($id: ID!, $after: String) {
        product(id: $id) {
          id title onlineStorePreviewUrl
          options { name optionValues { name } }
          media(first: 250) { nodes { id alt mediaContentType preview { image { url } } } }
          metafield(namespace: "convertria", key: "imagens_variacao") { value }
          variants(first: 100, after: $after) {
            pageInfo { hasNextPage endCursor }
            nodes { sku selectedOptions { name value } media(first: 1) { nodes { id } } }
          }
        }
      }
    GQL
    private_constant :PRODUCT_QUERY

    private

    def gql = @gql ||= Shopify::Client.new(@client)

    def query(text, variables = nil)
      gql.query(text, variables:)
    rescue Error
      raise
    rescue StandardError => e
      raise Error, friendly(e.message)
    end

    def mutate(text, variables, field)
      errors = query(text, variables).dig(field, 'userErrors').to_a
      raise Error, friendly(errors.map { |e| e['message'] }.join(', ')) if errors.any?
    end

    def set_metafield(owner_id, key, value)
      mutate(<<~GQL, { metafields: [{ ownerId: owner_id, namespace: NAMESPACE, key:, type: 'json', value: value.to_json }] }, 'metafieldsSet')
        mutation($metafields: [MetafieldsSetInput!]!) { metafieldsSet(metafields: $metafields) { userErrors { field message } } }
      GQL
    end

    def friendly(message)
      return message unless message.match?(/access denied|access scope|not authorized|permission/i)

      'A loja ainda não autorizou o app a editar produtos. Conecte a Shopify de novo em Integrações, no Convertria.'
    end

    # Produto já configurado que ganhou uma cor nova: ela ainda não tem fotos escolhidas.
    def missing_values(node, assignment)
      option = options(node).find { |o| o[:name] == assignment['opcao'] }
      option ? option[:values] - assignment['valores'].to_h.keys : []
    end

    def options(node) = node['options'].map { |o| { name: o['name'], values: o['optionValues'].pluck('name') } }

    def parse(json)
      value = json.present? ? JSON.parse(json) : {}
      value.is_a?(Hash) ? value : {}
    rescue JSON::ParserError
      {}
    end

    def gid(type, id) = "gid://shopify/#{type}/#{id.to_s[/\d+\z/]}"

    def legacy_id(gid) = gid.to_s.split('/').last.to_i
  end
end
