module Nuvemshop
  # Grava pedidos, clientes e produtos da Nuvemshop nas mesmas tabelas da Shopify, para
  # campanhas, segmentos e painéis funcionarem igual. Os ids da Nuvemshop entram nas colunas
  # shopify_* com o prefixo "nuvemshop-": esses índices são únicos na tabela inteira e um id
  # numérico da Nuvemshop poderia coincidir com o de um pedido Shopify de outro cliente.
  class Importer
    ID_PREFIX = 'nuvemshop-'.freeze
    # Pagamento que não chegou a ser concluído: não é venda.
    SKIPPED_PAYMENT_STATUSES = %w[abandoned].freeze
    CANCELLED_PAYMENT_STATUSES = %w[voided].freeze

    def self.external_id(id)
      "#{ID_PREFIX}#{id}"
    end

    def initialize(client)
      @client = client
    end

    def import_order(data)
      return if SKIPPED_PAYMENT_STATUSES.include?(data['payment_status'].to_s)

      customer = data['customer'].is_a?(Hash) && data['customer']['id'].present? ? import_customer(data['customer']) : nil
      created_at = parse_time(data['created_at']) || Time.current
      order = Order.find_or_initialize_by(client_id: @client.id, shopify_order_id: self.class.external_id(data['id']))

      order.assign_attributes(
        shopify_order_number: "##{data['number']}",
        shopify_creation_date: created_at,
        location_id: location.id,
        customer_id: customer&.id || order.customer_id,
        subtotal_price: data['subtotal'],
        total_discounts: data['discount'],
        total_price: data['total'],
        total_shipping_price: shipping_price(data),
        discount_code: coupon_codes(data),
        cancelled_at: cancelled_at(data),
        tracking_number: data['shipping_tracking_number'].presence || order.tracking_number,
        tracking_url: data['shipping_tracking_url'].presence || order.tracking_url,
        fulfilled_at: parse_time(data['shipped_at']) || order.fulfilled_at
      )
      order.created_at = created_at if order.new_record?
      order.save! if order.changed?

      import_line_items(order, data['products'])
      order
    end

    def import_customer(data)
      customer = Customer.find_or_initialize_by(shopify_customer_id: self.class.external_id(data['id']))
      first_name, last_name = data['name'].to_s.strip.split(/\s+/, 2)

      customer.assign_attributes(
        client_id: @client.id,
        first_name:,
        last_name:,
        email: data['email'].presence,
        phone: data['phone'].presence,
        total_spent: data['total_spent'].presence || customer.total_spent,
        currency: data['total_spent_currency'].presence || customer.currency,
        email_marketing_state: marketing_state(data),
        shopify_created_at: parse_time(data['created_at']) || customer.shopify_created_at,
        shopify_updated_at: parse_time(data['updated_at']) || customer.shopify_updated_at
      )
      assign_address(customer, data['default_address'])
      customer.save! if customer.changed?
      customer
    end

    # Uma linha da tabela products por variação, como na Shopify.
    def import_product(data)
      name = localized(data['name'])
      image = Array(data['images']).first&.dig('src')

      Array(data['variants']).each do |variant|
        product = Product.find_or_initialize_by(client_id: @client.id,
                                                shopify_variant_id: self.class.external_id(variant['id']))
        promotional = variant['promotional_price'].presence
        options = Array(variant['values']).map { |value| localized(value) }
        stock = variant['stock']

        product.assign_attributes(
          shopify_product_id: self.class.external_id(data['id']),
          shopify_product_name: name,
          sku: variant['sku'].presence,
          price: promotional || variant['price'],
          compare_at_price: promotional ? variant['price'] : nil,
          cost: variant['cost'].presence || product.cost,
          option1: options[0], option2: options[1], option3: options[2],
          tags: data['tags'].presence,
          image_url: image,
          inventory_quantity: stock.to_s.match?(/\A-?\d+\z/) ? stock.to_i : nil,
          inventory_tracked: stock.to_s.match?(/\A-?\d+\z/),
          product_status: data['published'] == false ? 'draft' : 'active'
        )
        product.save! if product.changed?
      end
    end

    def remove_product(product_id)
      Product.where(client_id: @client.id, shopify_product_id: self.class.external_id(product_id))
             .update_all(product_status: 'archived', updated_at: Time.current)
    end

    private

    def import_line_items(order, items)
      existing = order.order_items.index_by(&:sku)

      Array(items).each do |item|
        sku = item['sku'].presence
        next unless sku

        price = item['price'].to_f
        quantity = item['quantity'].to_i
        if (line = existing[sku])
          line.update!(price:, quantity:) if line.price.to_f != price || line.quantity != quantity
        else
          product_id = Product.where(client_id: @client.id, sku:).pick(:id)
          existing[sku] = order.order_items.create!(product_id:, sku:, price:, quantity:, canceled: false)
        end
      end
    end

    def location
      @location ||= Location.find_or_create_by!(slug: @client.name.parameterize) do |loc|
        loc.name = @client.name
        loc.client_id = @client.id
      end
    end

    # A Nuvemshop não devolve o frete pago pelo cliente no pedido: total - (subtotal - desconto).
    def shipping_price(data)
      return data['shipping_cost_customer'] if data['shipping_cost_customer'].present?

      value = data['total'].to_d - (data['subtotal'].to_d - data['discount'].to_d)
      value.positive? ? value.round(2) : 0
    end

    def coupon_codes(data)
      Array(data['coupon']).filter_map { |c| c.is_a?(Hash) ? c['code'] : c }.join(', ').presence
    end

    def cancelled_at(data)
      return parse_time(data['cancelled_at']) || parse_time(data['updated_at']) || Time.current if data['status'] == 'cancelled'
      return parse_time(data['updated_at']) || Time.current if CANCELLED_PAYMENT_STATUSES.include?(data['payment_status'].to_s)

      nil
    end

    def marketing_state(data)
      return nil unless data.key?('accepts_marketing')

      ActiveModel::Type::Boolean.new.cast(data['accepts_marketing']) ? 'subscribed' : 'not_subscribed'
    end

    def assign_address(customer, address)
      return unless address.is_a?(Hash) && address.present?

      customer.assign_attributes(
        default_address_name: address['name'],
        default_address_phone: address['phone'],
        default_address_address1: [address['address'], address['number']].compact_blank.join(', '),
        default_address_address2: [address['floor'], address['locality']].compact_blank.join(' - ').presence,
        default_address_city: address['city'],
        default_address_province: address['province'],
        default_address_country: address['country'],
        default_address_country_code: address['country'],
        default_address_zip: address['zipcode']
      )
    end

    # Nome de produto vem por idioma ({ "pt" => "Vestido" }).
    def localized(value)
      return value.to_s.presence unless value.is_a?(Hash)

      (value['pt'] || value['es'] || value['en'] || value.values.first).to_s.presence
    end

    def parse_time(value)
      value.present? ? Time.zone.parse(value.to_s) : nil
    rescue ArgumentError
      nil
    end
  end
end
