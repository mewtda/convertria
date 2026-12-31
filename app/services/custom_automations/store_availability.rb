module CustomAutomations
  # "Consultar disponibilidade em loja" na página de produto (Fernanda Farah: loja Belvedere). Os dados da loja ficam
  # na configuração da automação; o saldo vem do local da loja na Shopify e sai daqui só como tem / não tem.
  class StoreAvailability
    KIND = 'store_availability'.freeze
    CACHE_TTL = 2.minutes
    FIELDS = %w[store_name address map_url contact_name whatsapp].freeze
    DEFAULTS = { 'store_name' => 'Loja Belvedere', 'address' => 'Belvedere · Belo Horizonte',
                 'map_url' => 'https://maps.app.goo.gl/poVR53esA9Vy81VB8', 'contact_name' => 'Betania',
                 'whatsapp' => '38 99862-6999' }.freeze

    QUERY = <<~GRAPHQL.freeze
      query($id: ID!, $location: ID!) {
        product(id: $id) {
          variants(first: 100) {
            nodes {
              legacyResourceId
              inventoryItem { inventoryLevel(locationId: $location) { quantities(names: ["available"]) { quantity } } }
            }
          }
        }
      }
    GRAPHQL

    def self.for_shop(shop)
      domain = shop.to_s.downcase
      return unless domain.match?(/\A[a-z0-9-]+\.myshopify\.com\z/)

      client = Client.where(shopify_shop_url: [domain, "https://#{domain}", "https://#{domain}/"]).detect { |c| available_for?(c) }
      new(client) if client
    end

    def self.available_for?(client) = client.present? && Registry.routines_for(client).key?(KIND)

    attr_reader :client

    def initialize(client, shopify: nil)
      @client = client
      @shopify = shopify
    end

    def setting = @setting ||= CustomAutomationSetting.for(client, KIND)

    def enabled? = setting.enabled?(default: routine.fetch(:enabled_by_default))

    def store = DEFAULTS.merge(setting.settings.slice(*FIELDS))

    # false (sem gravar) quando faltar o nome, o WhatsApp não for válido ou o link do mapa não for https.
    def update(attributes)
      values = attributes.to_h.stringify_keys.slice(*FIELDS).transform_values { |v| v.to_s.strip.first(200) }
      merged = store.merge(values)
      return false if merged['store_name'].blank? || Whatsapp::Phone.normalize(merged['whatsapp']).nil?
      return false unless merged['map_url'].blank? || merged['map_url'].match?(%r{\Ahttps://\S+\z})

      setting.settings = setting.settings.merge(values)
      setting.save
    end

    def payload(product_id)
      data = store
      { active: true, store: data.slice('store_name', 'address', 'map_url', 'contact_name', 'whatsapp'),
        whatsapp_number: Whatsapp::Phone.normalize(data['whatsapp']).to_s.delete_prefix('+'), variants: variants(product_id) }
    end

    private

    def routine = Registry.routine(KIND)

    # { "id da variante" => tem na loja }. Se a Shopify falhar, vai vazio e o tema só oferece o WhatsApp.
    def variants(product_id)
      Rails.cache.fetch(['store_availability', client.id, product_id.to_s], expires_in: CACHE_TTL) { fetch_variants(product_id) }
    rescue StandardError => e
      Rails.logger.warn("[StoreAvailability] client #{client.id}, produto #{product_id}: #{e.message}")
      {}
    end

    def fetch_variants(product_id)
      shopify = @shopify || Shopify::Client.new(client)
      data = shopify.query(QUERY, variables: { id: "gid://shopify/Product/#{product_id}",
                                               location: "gid://shopify/Location/#{routine.dig(:options, :location_id)}" })
      Array(data.dig('product', 'variants', 'nodes')).to_h do |node|
        level = node.dig('inventoryItem', 'inventoryLevel', 'quantities')&.first
        [node['legacyResourceId'].to_s, level.to_h['quantity'].to_i.positive?]
      end
    end
  end
end
