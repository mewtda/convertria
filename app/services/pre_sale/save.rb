module PreSale
  # Salva a pré-venda das variantes de um produto (tela do app na Shopify).
  # Estoque: a quantidade de pré-venda entra no estoque disponível do local escolhido; editar ajusta pela
  # diferença; encerrar tira as unidades que não venderam. Variantes em pré-venda ficam sem venda além do estoque.
  class Save
    Result = Struct.new(:ok, :error, :variants, keyword_init: true)

    # items: [{ variant_id:, quantity:, arrives_on:, active: }]  (active: false = encerrar)
    def self.call(...) = new(...).call

    def initialize(client, product_id:, location_id:, items:, webhook_url: nil, api: nil)
      @client = client
      @product_id = product_id.to_i
      @location_id = location_id
      @items = items
      @webhook_url = webhook_url
      @api = api || ShopifyApi.new(client)
    end

    def call
      return failure('Escolha o local do estoque.') if @location_id.blank?

      product = @api.product(@product_id)
      variants_by_id = product[:variants].index_by { |v| v[:id] }
      changes = @items.filter_map { |item| build_change(item, product, variants_by_id) }
      return failure(@error) if @error

      # Cada variante é gravada logo depois de mexer no estoque dela: se algo falhar no meio, salvar de novo
      # não soma o estoque duas vezes.
      changes.each do |record, variant, delta|
        @api.adjust_inventory(variant, @location_id, delta)
        record.save!
      end
      records = changes.map(&:first)
      @api.deny_overselling(@product_id, records.select(&:active?).map(&:shopify_variant_id))
      @api.write_metafields(records)
      ensure_webhooks if records.any?(&:active?)

      Result.new(ok: true, variants: records)
    rescue StandardError => e
      Rails.logger.error("[PreSale::Save] cliente #{@client.id} produto #{@product_id}: #{e.class} #{e.message}")
      failure(e.message)
    end

    private

    def build_change(item, product, variants_by_id)
      variant = variants_by_id[item[:variant_id].to_i] or return
      record = @client.pre_sale_variants.find_or_initialize_by(shopify_variant_id: variant[:id])
      return if record.new_record? && !ActiveModel::Type::Boolean.new.cast(item[:active])

      old_quantity = record.new_record? ? 0 : record.quantity
      if ActiveModel::Type::Boolean.new.cast(item[:active])
        arrives_on = parse_date(item[:arrives_on])
        quantity = item[:quantity].to_i
        return invalid("#{variant[:title]}: informe a data de chegada.") unless arrives_on
        return invalid("#{variant[:title]}: a data de chegada já passou.") if arrives_on < Date.current
        return invalid("#{variant[:title]}: a quantidade precisa ser maior que zero.") unless quantity.positive?
        return invalid("#{variant[:title]}: já foram vendidas #{record.sold} unidades; a quantidade não pode ser menor.") if quantity < record.sold

        record.assign_attributes(quantity:, arrives_on:, active: true)
      else
        record.assign_attributes(quantity: record.sold, active: false) # encerrar: some com o que não vendeu
      end
      record.assign_attributes(shopify_product_id: product[:id], product_title: product[:title], variant_title: variant[:title],
                               shopify_location_id: @location_id)
      [record, variant, record.quantity - old_quantity]
    end

    def ensure_webhooks
      @api.ensure_order_webhooks(@webhook_url) if @webhook_url.present?
    rescue StandardError => e
      Rails.logger.warn("[PreSale::Save] webhooks de pedido do cliente #{@client.id}: #{e.message}")
    end

    def parse_date(value)
      Date.iso8601(value.to_s)
    rescue Date::Error
      nil
    end

    def invalid(message)
      @error ||= message
      nil
    end

    def failure(message) = Result.new(ok: false, error: message, variants: [])
  end
end
