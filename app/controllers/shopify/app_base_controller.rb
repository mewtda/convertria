module Shopify
  # Base das telas do app próprio de cada loja dentro do admin da Shopify (/shopify/apps/<slug>).
  # As páginas não têm dados (só o Client ID público, para a App Bridge); os dados vêm por fetch com o session
  # token da App Bridge, conferido com o secret do app desse cliente (Shopify::SessionToken).
  class AppBaseController < ActionController::Base
    layout 'shopify_app'

    skip_forgery_protection
    before_action :set_client
    after_action :allow_shopify_frame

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
      return if @client.shopify_app_module?(key)

      request.format.json? || request.authorization.present? ? render(json: { error: 'Este módulo não está ativo para a sua loja.' }, status: :forbidden) : redirect_to(shopify_app_path(client_slug: @client.slug))
    end

    def allow_shopify_frame
      response.headers.delete('X-Frame-Options')
      shop = @client&.shopify_shop_url
      response.headers['Content-Security-Policy'] = "frame-ancestors #{[(shop && "https://#{shop}"), 'https://admin.shopify.com'].compact.join(' ')}"
    end
  end
end
