module PreSale
  # Um pedido no formato que a pré-venda usa, venha do webhook (REST) ou da rotina diária (GraphQL).
  module OrderPayload
    PROPERTY = 'Pré-venda'.freeze

    module_function

    def from_rest(order)
      customer = order['customer'] || {}
      {
        id: order['id'].to_i, name: order['name'], created_at: parse_time(order['created_at']), currency: order['currency'],
        cancelled_at: parse_time(order['cancelled_at']),
        customer: { id: customer['id']&.to_i, name: [customer['first_name'], customer['last_name']].compact_blank.join(' ').presence,
                    email: customer['email'].presence || order['email'], phone: customer['phone'].presence || order['phone'] },
        line_items: Array(order['line_items']).map do |item|
          { id: item['id'].to_i, variant_id: item['variant_id']&.to_i, quantity: item['quantity'].to_i, title: item['title'],
            total: (item['price'].to_d * item['quantity'].to_i) - item['total_discount'].to_d,
            variant_title: item['variant_title'], properties: Array(item['properties']).to_h { |p| [p['name'].to_s, p['value'].to_s] } }
        end
      }
    end

    def from_graphql(node)
      customer = node['customer'] || {}
      {
        id: legacy(node['id']), name: node['name'], created_at: parse_time(node['createdAt']), cancelled_at: parse_time(node['cancelledAt']),
        currency: node.dig('lineItems', 'nodes', 0, 'discountedTotalSet', 'shopMoney', 'currencyCode'),
        customer: { id: customer['id'] && legacy(customer['id']),
                    name: [customer['firstName'], customer['lastName']].compact_blank.join(' ').presence,
                    email: customer.dig('defaultEmailAddress', 'emailAddress').presence || node['email'],
                    phone: customer.dig('defaultPhoneNumber', 'phoneNumber').presence || node['phone'] },
        line_items: node.dig('lineItems', 'nodes').to_a.map do |item|
          { id: legacy(item['id']), variant_id: item.dig('variant', 'id') && legacy(item.dig('variant', 'id')),
            quantity: item['quantity'].to_i, title: item['title'], variant_title: item['variantTitle'],
            total: item.dig('discountedTotalSet', 'shopMoney', 'amount')&.to_d,
            properties: Array(item['customAttributes']).to_h { |a| [a['key'].to_s, a['value'].to_s] } }
        end
      }
    end

    def parse_time(value) = value.present? ? Time.zone.parse(value.to_s) : nil

    def legacy(gid) = gid.to_s.split('/').last.to_i
  end
end
