module CustomAutomations
  # Pedidos do site e o local que a Shopify escolheu para separar cada um (StoreOrder). Só leitura.
  class StoreOrderShopify
    LOCATION_ID = 'gid://shopify/Location/111351529781'.freeze # Belvedere
    # Sem ele a Shopify esconde a separação dos locais da loja, e nenhum pedido pareceria ser da Belvedere.
    SCOPE = 'read_merchant_managed_fulfillment_orders'.freeze

    class Error < StandardError; end
    # A Shopify não respondeu: vale tentar de novo.
    class Unavailable < Error; end

    Order = Struct.new(:id, :name, :date, :paid, :cancelled, :locations, :items, keyword_init: true) do
      def store? = locations.include?(LOCATION_ID)
      def mixed? = store? && locations.size > 1

      # O Tiny pode guardar o id ou o número do pedido, com ou sem "#".
      def keys = [id.split('/').last, name, name.delete_prefix('#')].uniq
    end

    ORDERS = <<~GRAPHQL.freeze
      query($cursor: String, $query: String!) {
        orders(first: 25, after: $cursor, query: $query, sortKey: CREATED_AT) {
          pageInfo { hasNextPage endCursor }
          nodes {
            id name createdAt cancelledAt displayFinancialStatus
            fulfillmentOrders(first: 5) { nodes { status assignedLocation { location { id } } } }
          }
        }
      }
    GRAPHQL

    ORDER = <<~GRAPHQL.freeze
      query($id: ID!) {
        order(id: $id) {
          id name createdAt cancelledAt displayFinancialStatus
          fulfillmentOrders(first: 5) {
            nodes {
              status assignedLocation { location { id } }
              lineItems(first: 50) { nodes { sku totalQuantity } }
            }
          }
        }
      }
    GRAPHQL

    def initialize(client, api: nil)
      @client = client
      @api = api
    end

    def check_access!
      data = query('{ currentAppInstallation { accessScopes { handle } } }')
      return if data.dig('currentAppInstallation', 'accessScopes').any? { |s| s['handle'] == SCOPE }

      raise Error, "O app da Shopify não tem o escopo #{SCOPE}: sem ele não dá para saber quais pedidos são da Belvedere. Adicione o escopo no app da loja."
    end

    def store_orders(since:)
      orders = []
      cursor = nil
      loop do
        page = query(ORDERS, cursor:, query: "created_at:>='#{since.iso8601}'")['orders']
        orders.concat(page['nodes'].map { |node| build(node) })
        break unless page.dig('pageInfo', 'hasNextPage')

        cursor = page.dig('pageInfo', 'endCursor')
      end
      orders.select(&:store?)
    end

    def find(id)
      node = query(ORDER, id:)['order'] or raise Error, 'Pedido não encontrado na Shopify.'
      build(node)
    end

    private

    def build(node)
      parts = node['fulfillmentOrders']['nodes'].reject { |f| f['status'] == 'CANCELLED' }
      lines = parts.flat_map { |f| f.dig('lineItems', 'nodes') || [] }.reject { |l| l['totalQuantity'].to_i.zero? }
      Order.new(id: node['id'], name: node['name'], date: Time.zone.parse(node['createdAt']).in_time_zone(Sales::LocalDate::TIME_ZONE).to_date,
                paid: node['displayFinancialStatus'] == 'PAID', cancelled: node['cancelledAt'].present?,
                locations: parts.map { |f| f.dig('assignedLocation', 'location', 'id') }.uniq,
                items: lines.each_with_object(Hash.new(0)) { |l, sum| sum[l['sku'].to_s.strip] += l['totalQuantity'].to_i })
    end

    def query(graphql, **variables)
      @api ||= Shopify::Client.new(@client)
      @api.query(graphql, variables: variables.presence)
    rescue Error
      raise
    rescue StandardError => e
      raise Unavailable, "Shopify: #{e.message.truncate(200)}"
    end
  end
end
