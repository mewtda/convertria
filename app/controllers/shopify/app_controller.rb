module Shopify
  # App próprio de cada loja dentro do admin da Shopify. Cada cliente tem o seu (App URL /shopify/apps/<slug>)
  # e a tela mostra só os módulos ligados para ele (Client#shopify_app_modules); hoje: Pré-venda.
  # A página em si não tem dados (só o Client ID público, para a App Bridge); tudo vem por fetch com o session
  # token da App Bridge, conferido com o secret do app desse cliente (Shopify::SessionToken).
  class AppController < ActionController::Base
    layout 'shopify_app'

    skip_forgery_protection
    before_action :set_client, except: :legacy
    before_action :authenticate_session_token!, except: %i[show legacy]
    before_action -> { require_module!('pre_venda') }, only: %i[state product save]
    after_action :allow_shopify_frame

    def show; end

    # O App URL antigo (/shopify/app?shop=...) leva para o endereço do cliente, com os mesmos parâmetros.
    def legacy
      client = ::Client.find_by(shopify_shop_url: params[:shop].to_s.presence || '-')
      return render plain: 'Abra o app pelo admin da Shopify.', status: :not_found unless client&.slug

      redirect_to shopify_app_path(client_slug: client.slug, **request.query_parameters.symbolize_keys)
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

    private

    def set_client
      @client = ::Client.find_by(slug: params[:client_slug])
      render plain: 'App não encontrado.', status: :not_found unless @client&.shopify_app_configured?
    end

    # O token tem que ser do app deste cliente (o da URL).
    def authenticate_session_token!
      token_client, = Shopify::SessionToken.verify!(request.authorization.to_s[/\ABearer (.+)\z/, 1])
      return head :unauthorized unless token_client == @client

      render json: { error: 'A loja ainda não está conectada ao Convertria.' }, status: :forbidden unless @client.shopify_configured?
    rescue Shopify::SessionToken::Invalid
      head :unauthorized
    end

    def require_module!(key)
      render json: { error: 'Este módulo não está ativo para a sua loja.' }, status: :forbidden unless @client.shopify_app_module?(key)
    end

    def api = @api ||= PreSale::ShopifyApi.new(@client)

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

    def allow_shopify_frame
      response.headers.delete('X-Frame-Options')
      shop = @client&.shopify_shop_url
      response.headers['Content-Security-Policy'] = "frame-ancestors #{[(shop && "https://#{shop}"), 'https://admin.shopify.com'].compact.join(' ')}"
    end
  end
end
