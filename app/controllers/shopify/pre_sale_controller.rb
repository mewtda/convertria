module Shopify
  # Módulo Pré-venda do app da loja: Produtos (configurar), Vendas, Relatórios e planilhas.
  class PreSaleController < AppBaseController
    PAGES = %i[products_page sales_page reports_page settings_page].freeze

    before_action :authenticate_session_token!, except: PAGES + [:download]
    before_action -> { require_module!('pre_venda') }

    def products_page; end
    def sales_page; end
    def reports_page; end
    def settings_page; end

    def settings_data
      render json: { texts: @client.pre_sale_texts, defaults: ::Client::PRE_SALE_TEXT_DEFAULTS }
    end

    # Salva os textos no Convertria e no metafield da loja (o tema mostra na hora).
    def save_settings
      texts = params.require(:texts).permit(*::Client::PRE_SALE_TEXT_DEFAULTS.keys).to_h.transform_values { |v| v.to_s.strip.first(120) }
      return render json: { error: 'A mensagem precisa ter {dias}.' }, status: :unprocessable_entity if texts['mensagem'].present? && !texts['mensagem'].include?('{dias}')

      @client.update!(pre_sale_settings: @client.pre_sale_settings.merge(texts))
      api.write_shop_texts(@client.pre_sale_texts)
      render json: { ok: true, texts: @client.pre_sale_texts }
    rescue PreSale::ShopifyApi::Error, StandardError => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def state
      render json: { locations: api.locations, products: products_json }
    end

    def product
      product = api.product(params[:id])
      configs = @client.pre_sale_variants.where(shopify_product_id: product[:id]).index_by(&:shopify_variant_id)
      render json: product.merge(variants: product[:variants].map { |v| variant_json(v, configs[v[:id]]) })
    rescue PreSale::ShopifyApi::Error => e
      render json: { error: e.message }, status: :not_found
    end

    def save
      items = params.require(:items).map { |i| i.permit(:variant_id, :quantity, :arrives_on, :active).to_h.symbolize_keys }
      result = PreSale::Save.call(@client, product_id: params[:id], location_id: params[:location_id], items:,
                                           webhook_url: shopify_webhooks_url, api:)
      return render json: { error: result.error }, status: :unprocessable_entity unless result.ok

      render json: { ok: true, products: products_json }
    end

    SALES_LIMIT = 500

    def sales_data
      report = PreSale::Report.new(@client, filter_params)
      items = report.items.limit(SALES_LIMIT + 1).to_a
      render json: { products: report.products, truncated: items.size > SALES_LIMIT, summary: report.summary,
                     items: items.first(SALES_LIMIT).map { |i| item_json(i) } }
    end

    def report_data
      report = PreSale::Report.new(@client, filter_params)
      render json: { products: report.products, summary: report.summary, by_variant: report.by_variant, by_arrival: report.by_arrival }
    end

    # Atendido ou não atendido (com justificativa): vale para o pedido todo e marca a tag no pedido da Shopify.
    def set_outcome
      result = PreSale::SetOutcome.call(@client, order_id: params[:order_id], outcome: params[:atendimento], note: params[:justificativa], api:)
      return render json: { error: result.error }, status: :unprocessable_entity unless result.ok

      render json: { ok: true }
    end

    # A planilha abre numa aba nova (fora do iframe, sem session token): o link leva os filtros assinados e vale 5 minutos.
    def export_link
      kind = params[:tipo].presence_in(%w[vendas relatorio]) or return head(:bad_request)
      token = verifier.generate({ 'client_id' => @client.id, 'tipo' => kind, 'filtros' => filter_params.to_h }, expires_in: 5.minutes)
      render json: { url: shopify_app_pre_sale_download_url(client_slug: @client.slug, token:) }
    end

    def download
      data = verifier.verify(params[:token])
      return head :not_found unless data['client_id'] == @client.id

      report = PreSale::Report.new(@client, data['filtros'].symbolize_keys)
      sheet = data['tipo'] == 'vendas' ? Spreadsheets::PreSaleSales.new(report) : Spreadsheets::PreSaleReport.new(report)
      send_data sheet.to_xlsx, filename: sheet.filename, type: sheet.content_type
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      render plain: 'Link vencido. Gere a planilha de novo pelo app.', status: :gone
    end

    private

    def api = @api ||= PreSale::ShopifyApi.new(@client)

    def verifier = Rails.application.message_verifier(:pre_sale_export)

    def filter_params = params.permit(:de, :ate, :produto, :status, :chegada, :atendimento)

    def products_json
      @client.pre_sale_variants.order(:product_title, :variant_title).group_by(&:shopify_product_id).map do |product_id, variants|
        { id: product_id, title: variants.first.product_title,
          variants: variants.map { |v| { title: v.variant_title, quantity: v.quantity, sold: v.sold, arrives_on: v.arrives_on.iso8601, selling: v.selling? } } }
      end
    end

    def variant_json(variant, config)
      { id: variant[:id], title: variant[:title], sku: variant[:sku], available: variant[:available],
        pre_sale: config && { quantity: config.quantity, sold: config.sold, arrives_on: config.arrives_on.iso8601,
                              active: config.active?, selling: config.selling?, location_id: config.shopify_location_id } }
    end

    def item_json(item)
      { order_id: item.shopify_order_id, order_name: item.order_name, ordered_at: item.ordered_at&.iso8601,
        customer: item.customer_name, email: item.customer_email, phone: item.customer_phone,
        product: item.product_title, variant: item.variant_title, quantity: item.quantity, total: item.total_price&.to_f,
        arrives_on: item.arrives_on.iso8601, status: PreSale::Report.status_label(item),
        outcome: item.outcome, outcome_note: item.outcome_note, outcome_at: item.outcome_at&.iso8601 }
    end
  end
end
