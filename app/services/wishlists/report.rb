module Wishlists
  # Relatório de Favoritos (bandeirinha dos cards) num período:
  #  - números: favoritadas, desfavoritadas, pessoas que favoritaram (navegadores), clientes logadas com favoritos;
  #  - favoritadas por dia;
  #  - produtos mais favoritados (no período e salvos hoje nas contas) e quantos foram comprados depois;
  #  - clientes logadas com favoritos: o que salvaram e se já compraram algum.
  #
  # "Comprou depois" = pedido não cancelado da cliente com o produto, feito depois de ela salvar os favoritos.
  class Report
    PRESETS = Sales::ProductAbc::PRESETS
    DEFAULT_PRESET = '30'.freeze

    ProductRow = Struct.new(:product_id, :name, :image_url, :adds, :removes, :saved, :bought, keyword_init: true)
    CustomerRow = Struct.new(:wishlist, :customer, :products, :bought_ids, keyword_init: true) do
      def name = customer&.name.presence || customer&.email.presence || "Cliente #{wishlist.shopify_customer_id}"
      def bought? = bought_ids.any?
    end

    attr_reader :client, :from, :to, :preset

    def initialize(client:, preset: nil, from: nil, to: nil)
      @client = client
      @from, @to, @preset = Sales::ProductAbc.period_for(preset.presence || (DEFAULT_PRESET unless from && to), from:, to:)
    end

    def range = from.beginning_of_day..to.end_of_day

    def counts = @counts ||= events.group(:kind).count
    def adds = counts['add'].to_i
    def removes = counts['remove'].to_i
    def visitors = @visitors ||= events.where(kind: 'add').where.not(visitor_id: nil).distinct.count(:visitor_id)
    def customers_with_items = wishlists.size
    def saved_items = wishlists.sum { |w| w.product_ids.size }
    def any? = adds.positive? || wishlists.any?

    def daily
      by_day = events.where(kind: 'add').group("DATE(wishlist_events.created_at AT TIME ZONE 'UTC' AT TIME ZONE '#{Time.zone.tzinfo.name}')").count
      (from..to).map { |day| [day, by_day[day].to_i] }
    end

    def products(limit: 30)
      adds_by = events.where(kind: 'add').group(:shopify_product_id).count
      removes_by = events.where(kind: 'remove').group(:shopify_product_id).count
      saved_by = wishlists.flat_map(&:product_ids).tally
      bought_by = customer_rows.flat_map(&:bought_ids).tally
      ids = (adds_by.keys | saved_by.keys).sort_by { |id| [-(saved_by[id].to_i + adds_by[id].to_i), id] }.first(limit)
      ids.map do |id|
        info = product_info[id]
        ProductRow.new(product_id: id, name: info&.shopify_product_name || "Produto #{id}", image_url: info&.image_url,
                       adds: adds_by[id].to_i, removes: removes_by[id].to_i, saved: saved_by[id].to_i, bought: bought_by[id].to_i)
      end
    end

    # Clientes logadas com favoritos salvos (mais recentes primeiro). only: 'nao_comprou' deixa só quem ainda não comprou.
    def customer_rows(only: nil)
      @customer_rows ||= begin
        customers = client.customers.where(shopify_customer_id: wishlists.map { |w| w.shopify_customer_id.to_s }).index_by(&:shopify_customer_id)
        wishlists.map do |w|
          customer = customers[w.shopify_customer_id.to_s]
          CustomerRow.new(wishlist: w, customer:, products: w.product_ids.map { |id| product_info[id] || id },
                          bought_ids: bought_ids(customer, w))
        end
      end
      only == 'nao_comprou' ? @customer_rows.reject(&:bought?) : @customer_rows
    end

    private

    def events = client.wishlist_events.where(created_at: range)

    def wishlists
      @wishlists ||= client.customer_wishlists.with_items.order(updated_at: :desc).to_a
    end

    # Um produto da Shopify tem uma linha por variante em products: nome e foto da primeira.
    def product_info
      @product_info ||= begin
        ids = (wishlists.flat_map(&:product_ids) + events.distinct.pluck(:shopify_product_id)).uniq
        Product.where(client_id: client.id, shopify_product_id: ids).order(:id).group_by(&:shopify_product_id).transform_values(&:first)
      end
    end

    def bought_ids(customer, wishlist)
      return [] unless customer

      OrderItem.joins(:order, :product)
               .merge(Order.not_cancelled)
               .where(orders: { customer_id: customer.id }, canceled: false)
               .where('orders.shopify_creation_date >= ?', wishlist.created_at)
               .where(products: { shopify_product_id: wishlist.product_ids })
               .distinct.pluck('products.shopify_product_id')
    end
  end
end
