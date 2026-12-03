module OrderConfirmations
  # Pedidos da Shopify que mudaram desde `since`, com a data em que o pagamento foi aprovado.
  class PaidOrders
    PAID = %w[PAID PARTIALLY_REFUNDED].freeze
    CANCELLED = %w[REFUNDED VOIDED].freeze
    PAGE = 50

    Result = Struct.new(:shopify_order_id, :number, :created_at, :confirmed_at, :paid, :cancelled, :pos,
                        :first_name, :email, :phone, :total_price, keyword_init: true)

    def initialize(client, shopify: Shopify::Client.new(client))
      @shopify = shopify
    end

    def since(time)
      orders = []
      cursor = nil
      loop do
        page = @shopify.query(query(time, cursor)).fetch('orders')
        orders.concat(page['nodes'].map { |node| build(node) })
        break unless page.dig('pageInfo', 'hasNextPage')

        cursor = page.dig('pageInfo', 'endCursor')
      end
      orders
    end

    private

    def query(time, cursor)
      <<~GRAPHQL
        {
          orders(first: #{PAGE}, after: #{cursor.to_json}, sortKey: UPDATED_AT, query: #{"updated_at:>='#{time.utc.iso8601}'".to_json}) {
            pageInfo { hasNextPage endCursor }
            nodes {
              legacyResourceId name createdAt cancelledAt displayFinancialStatus sourceName email phone
              totalPriceSet { shopMoney { amount } }
              customer { firstName }
              shippingAddress { firstName phone }
              billingAddress { firstName phone }
              transactions(first: 20) { kind status processedAt }
            }
          }
        }
      GRAPHQL
    end

    def build(node)
      status = node['displayFinancialStatus']
      created_at = Time.zone.parse(node['createdAt'])
      addresses = [node['shippingAddress'], node['billingAddress']].compact
      Result.new(
        shopify_order_id: node['legacyResourceId'].to_s, number: node['name'], created_at:,
        confirmed_at: paid_at(node) || created_at, paid: PAID.include?(status),
        cancelled: node['cancelledAt'].present? || CANCELLED.include?(status), pos: node['sourceName'] == 'pos',
        first_name: first_name([node['customer'], *addresses]), email: node['email'].presence,
        phone: [node['phone'], *addresses.pluck('phone')].find(&:present?),
        total_price: node.dig('totalPriceSet', 'shopMoney', 'amount')
      )
    end

    # O pagamento que completou o pedido (Pix e boleto são aprovados depois da criação).
    def paid_at(node)
      Array(node['transactions']).select { |t| %w[SALE CAPTURE].include?(t['kind']) && t['status'] == 'SUCCESS' }
                                 .filter_map { |t| t['processedAt'] && Time.zone.parse(t['processedAt']) }.max
    end

    def first_name(people)
      people.compact.filter_map { |p| p['firstName'].to_s.split.first }.first&.capitalize
    end
  end
end
