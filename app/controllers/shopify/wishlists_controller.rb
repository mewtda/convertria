module Shopify
  # Módulo "Favoritos" do app da loja: o que as clientes salvam na bandeirinha dos produtos (Wishlists::Report) —
  # números do período, produtos mais favoritados e clientes logadas com favoritos (e se já compraram).
  class WishlistsController < AppBaseController
    TABS = { 'painel' => 'Painel', 'produtos' => 'Produtos', 'clientes' => 'Clientes' }.freeze

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('favoritos') }

    def page
      @tab = params[:tab].presence_in(TABS.keys) || 'painel'
    end

    def data
      report = Wishlists::Report.new(client: @client, preset: params[:periodo])
      label = Wishlists::Report::PRESETS[report.preset] || "#{I18n.l(report.from)} a #{I18n.l(report.to)}"
      payload = { period: { key: report.preset, label:, presets: Wishlists::Report::PRESETS } }
      case params[:report]
      when 'painel' then render json: payload.merge(overview(report))
      when 'produtos' then render json: payload.merge(products: products(report, 100))
      when 'clientes' then render json: payload.merge(customers: customers(report))
      else head :not_found
      end
    end

    private

    def overview(report)
      { totals: { adds: report.adds, removes: report.removes, visitors: report.visitors,
                  customers: report.customers_with_items, saved: report.saved_items },
        daily: report.daily.map { |day, value| { label: I18n.l(day, format: '%d/%m'), value: } },
        products: products(report, 10) }
    end

    def products(report, limit)
      report.products(limit:).map do |p|
        { id: p.product_id, name: p.name, image: p.image_url, adds: p.adds, removes: p.removes, saved: p.saved, bought: p.bought }
      end
    end

    def customers(report)
      report.customer_rows(only: params[:so].presence_in(%w[nao_comprou])).map do |row|
        w = row.wishlist
        { name: row.name, email: row.customer&.email, phone: row.customer&.phone, shopify_id: w.shopify_customer_id.to_s,
          products: row.products.map { |p| p.respond_to?(:shopify_product_name) ? p.shopify_product_name : "Produto #{p}" },
          bought: row.bought_ids.size, updated_at: I18n.l(w.updated_at, format: '%d/%m/%Y %H:%M'),
          synced_at: w.shopify_synced_at && I18n.l(w.shopify_synced_at, format: '%d/%m %H:%M'), error: w.shopify_error }
      end
    end
  end
end
