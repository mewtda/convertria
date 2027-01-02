module PreSale
  # O que a pré-venda faz na Shopify da loja: ler produto/estoque, somar estoque, travar a venda sem estoque,
  # gravar o metafield que o tema lê, marcar o pedido e assinar os webhooks de pedido.
  class ShopifyApi
    class Error < StandardError; end

    METAFIELD_NAMESPACE = 'convertria'.freeze
    METAFIELD_KEY = 'pre_venda'.freeze
    WEBHOOK_TOPICS = %w[ORDERS_CREATE ORDERS_CANCELLED].freeze

    def initialize(client, gql: nil)
      @client = client
      @gql = gql
    end

    def locations
      data = gql.query('{ locations(first: 50) { nodes { id name isActive } } }')
      data.dig('locations', 'nodes').select { |l| l['isActive'] }.map { |l| { id: l['id'], name: l['name'] } }
    end

    def product(product_id)
      data = gql.query(<<~GQL, variables: { id: gid('Product', product_id) })
        query($id: ID!) {
          product(id: $id) {
            id title
            featuredMedia { preview { image { url } } }
            variants(first: 100) {
              nodes {
                id title sku inventoryPolicy
                inventoryItem {
                  id tracked
                  inventoryLevels(first: 20) { nodes { location { id } quantities(names: ["available"]) { quantity } } }
                }
              }
            }
          }
        }
      GQL
      product = data['product'] or raise Error, 'Produto não encontrado na Shopify.'

      {
        id: legacy_id(product['id']), title: product['title'],
        image: product.dig('featuredMedia', 'preview', 'image', 'url'),
        variants: product.dig('variants', 'nodes').map do |v|
          levels = v.dig('inventoryItem', 'inventoryLevels', 'nodes').to_h do |level|
            [level.dig('location', 'id'), level['quantities'].first&.dig('quantity').to_i]
          end
          { id: legacy_id(v['id']), title: v['title'], sku: v['sku'], inventory_policy: v['inventoryPolicy'],
            inventory_item_id: v.dig('inventoryItem', 'id'), tracked: v.dig('inventoryItem', 'tracked'), available: levels }
        end
      }
    end

    # Soma (ou tira) unidades do estoque disponível no local. Liga o controle de estoque e o local se precisar.
    def adjust_inventory(variant, location_id, delta)
      return if delta.zero?

      unless variant[:tracked]
        mutate(<<~GQL, { id: variant[:inventory_item_id] }, 'inventoryItemUpdate')
          mutation($id: ID!) { inventoryItemUpdate(id: $id, input: { tracked: true }) { userErrors { field message } } }
        GQL
      end
      unless variant[:available].key?(location_id)
        mutate(<<~GQL, { item: variant[:inventory_item_id], location: location_id, key: SecureRandom.uuid }, 'inventoryActivate')
          mutation($item: ID!, $location: ID!, $key: String!) { inventoryActivate(inventoryItemId: $item, locationId: $location) @idempotent(key: $key) { userErrors { field message } } }
        GQL
      end
      # changeFromQuantity nulo = soma sem comparar com o saldo atual; ele e a chave @idempotent são obrigatórios na API 2026-04+.
      change = { delta:, inventoryItemId: variant[:inventory_item_id], locationId: location_id, changeFromQuantity: nil }
      mutate(<<~GQL, { input: { name: 'available', reason: 'correction', changes: [change] }, key: SecureRandom.uuid }, 'inventoryAdjustQuantities')
        mutation($input: InventoryAdjustQuantitiesInput!, $key: String!) { inventoryAdjustQuantities(input: $input) @idempotent(key: $key) { userErrors { field message } } }
      GQL
    end

    # Nunca vender além do estoque nas variantes em pré-venda.
    def deny_overselling(product_id, variant_ids)
      return if variant_ids.empty?

      variants = variant_ids.map { |id| { id: gid('ProductVariant', id), inventoryPolicy: 'DENY' } }
      mutate(<<~GQL, { product: gid('Product', product_id), variants: }, 'productVariantsBulkUpdate')
        mutation($product: ID!, $variants: [ProductVariantsBulkInput!]!) {
          productVariantsBulkUpdate(productId: $product, variants: $variants) { userErrors { field message } }
        }
      GQL
    end

    # pre_sale_variants: registros PreSaleVariant; grava o JSON de cada um na variante (até 25 por chamada).
    def write_metafields(pre_sale_variants)
      pre_sale_variants.each_slice(25) do |slice|
        metafields = slice.map do |v|
          { ownerId: v.variant_gid, namespace: METAFIELD_NAMESPACE, key: METAFIELD_KEY, type: 'json', value: v.metafield_value.to_json }
        end
        mutate(<<~GQL, { metafields: }, 'metafieldsSet')
          mutation($metafields: [MetafieldsSetInput!]!) { metafieldsSet(metafields: $metafields) { userErrors { field message } } }
        GQL
      end
    end

    # Textos da pré-venda no metafield da loja (convertria.pre_venda_textos), que o tema lê.
    def write_shop_texts(texts)
      shop_id = gql.query('{ shop { id } }').dig('shop', 'id')
      mutate(<<~GQL, { metafields: [{ ownerId: shop_id, namespace: METAFIELD_NAMESPACE, key: 'pre_venda_textos', type: 'json', value: texts.to_json }] }, 'metafieldsSet')
        mutation($metafields: [MetafieldsSetInput!]!) { metafieldsSet(metafields: $metafields) { userErrors { field message } } }
      GQL
    end

    def add_order_tag(order_id, tag)
      mutate(<<~GQL, { id: gid('Order', order_id), tags: [tag] }, 'tagsAdd')
        mutation($id: ID!, $tags: [String!]!) { tagsAdd(id: $id, tags: $tags) { userErrors { field message } } }
      GQL
    end

    def remove_order_tag(order_id, tag)
      mutate(<<~GQL, { id: gid('Order', order_id), tags: [tag] }, 'tagsRemove')
        mutation($id: ID!, $tags: [String!]!) { tagsRemove(id: $id, tags: $tags) { userErrors { field message } } }
      GQL
    end

    # Assina orders/create e orders/cancelled no endereço dado, sem duplicar o que já existe.
    def ensure_order_webhooks(callback_url)
      data = gql.query(<<~GQL)
        { webhookSubscriptions(first: 50) { nodes { topic uri } } }
      GQL
      existing = data.dig('webhookSubscriptions', 'nodes').map { |w| [w['topic'], w['uri']] }
      (WEBHOOK_TOPICS - existing.select { |_, url| url == callback_url }.map(&:first)).each do |topic|
        mutate(<<~GQL, { topic:, sub: { uri: callback_url, format: 'JSON' } }, 'webhookSubscriptionCreate')
          mutation($topic: WebhookSubscriptionTopic!, $sub: WebhookSubscriptionInput!) {
            webhookSubscriptionCreate(topic: $topic, webhookSubscription: $sub) { userErrors { field message } }
          }
        GQL
      end
    end

    # Pedidos criados desde `since`, no mesmo formato que OrderPayload.from_rest devolve (para a rotina diária).
    def orders_since(since)
      orders = []
      cursor = nil
      loop do
        data = gql.query(<<~GQL, variables: { query: "created_at:>=#{since.utc.iso8601}", after: cursor })
          query($query: String!, $after: String) {
            orders(first: 50, after: $after, query: $query) {
              pageInfo { hasNextPage endCursor }
              nodes {
                id name createdAt cancelledAt email phone
                customer { id firstName lastName defaultEmailAddress { emailAddress } defaultPhoneNumber { phoneNumber } }
                lineItems(first: 100) {
                  nodes { id quantity title variantTitle variant { id } customAttributes { key value } discountedTotalSet { shopMoney { amount currencyCode } } }
                }
              }
            }
          }
        GQL
        page = data['orders']
        orders.concat(page['nodes'].map { |node| OrderPayload.from_graphql(node) })
        break unless page.dig('pageInfo', 'hasNextPage')

        cursor = page.dig('pageInfo', 'endCursor')
      end
      orders
    end

    private

    def gql = @gql ||= Shopify::Client.new(@client)

    def mutate(query, variables, field)
      data = gql.query(query, variables:)
      errors = data.dig(field, 'userErrors').to_a
      raise Error, errors.map { |e| e['message'] }.join(', ') if errors.any?

      data
    end

    def gid(type, id) = id.to_s.start_with?('gid://') ? id.to_s : "gid://shopify/#{type}/#{id}"

    def legacy_id(gid) = gid.to_s.split('/').last.to_i
  end
end
