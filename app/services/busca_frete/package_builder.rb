module BuscaFrete
  # Consolida os itens num pacote único: pesos e alturas somados, maior
  # comprimento e largura (mesma heurística da Frenet).
  class PackageBuilder
    Package = Struct.new(:weight_kg, :length_cm, :width_cm, :height_cm, :value, keyword_init: true)

    class InvalidItems < StandardError; end

    MAX_ITEMS = 100
    MAX_QUANTITY = 999
    MIN_LENGTH = 16
    MIN_WIDTH = 11
    MIN_HEIGHT = 2
    MIN_WEIGHT = BigDecimal('0.1')

    def self.normalize_items(raw)
      list = Array(raw)
      raise InvalidItems, 'nenhum item' if list.empty?
      raise InvalidItems, 'itens demais' if list.size > MAX_ITEMS

      list.map do |item|
        item = item.respond_to?(:to_unsafe_h) ? item.to_unsafe_h : item.to_h
        item = item.transform_keys(&:to_s)
        product_id = item['product_id'].to_s[/\A\d+\z/]
        quantity = Integer(item['quantity'] || 1, exception: false)
        raise InvalidItems, 'item inválido' if product_id.nil? || quantity.nil? || !quantity.between?(1, MAX_QUANTITY)

        {
          'product_id' => product_id,
          'variant_id' => item['variant_id'].to_s[/\A\d+\z/],
          'quantity' => quantity,
          'grams' => [Integer(item['grams'] || 0, exception: false).to_i, 0].max,
          'price_cents' => [Integer(item['price_cents'] || 0, exception: false).to_i, 0].max
        }
      end
    end

    def initialize(setting, dimensions = {})
      @setting = setting
      @dimensions = dimensions
    end

    def build(items)
      weight = height = length = width = value = BigDecimal('0')
      items.each do |item|
        qty = item['quantity']
        dims = @dimensions.fetch(item['product_id'], {}) || {}
        unit_weight = item['grams'].positive? ? BigDecimal(item['grams']) / 1000 : @setting.default_weight_kg
        weight += unit_weight * qty
        height += dimension(dims, 'height', @setting.default_height_cm) * qty
        length = [length, dimension(dims, 'length', @setting.default_length_cm)].max
        width = [width, dimension(dims, 'width', @setting.default_width_cm)].max
        value += BigDecimal(item['price_cents']) * qty / 100
      end

      Package.new(weight_kg: [weight, MIN_WEIGHT].max.round(3), length_cm: [length, MIN_LENGTH].max.ceil,
                  width_cm: [width, MIN_WIDTH].max.ceil, height_cm: [height, MIN_HEIGHT].max.ceil, value: value.round(2))
    end

    private

    def dimension(dims, key, default)
      value = BigDecimal(dims[key].to_s, exception: false) if dims[key].present?
      value&.positive? ? value : BigDecimal(default.to_s)
    end
  end
end
