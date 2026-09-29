module BuscaFrete
  module App
    # Páginas do admin embutido. Autenticação por session token do App Bridge:
    # no primeiro carregamento vem em ?id_token=, nos fetch vem no Authorization.
    class BaseController < ActionController::Base
      skip_forgery_protection
      layout 'busca_frete/embedded'

      before_action :authenticate_shop!
      after_action :allow_shopify_admin_iframe

      helper_method :current_client, :app_path_for

      private

      attr_reader :current_client

      def authenticate_shop!
        token = request.authorization.to_s[/\ABearer (.+)\z/, 1] || params[:id_token]
        return unauthenticated! if token.blank?

        claims = SessionToken.decode(token)
        @current_client = Installer.ensure!(shop: claims[:shop], id_token: token)
      rescue SessionToken::Invalid, TokenExchange::Error => e
        Rails.logger.info("[BuscaFrete] sessão inválida: #{e.message}")
        unauthenticated!
      end

      def unauthenticated!
        if request.get? && request.format.html?
          redirect_to busca_frete_app_bounce_path(shop: params[:shop], host: params[:host], 'shopify-reload' => reload_target)
        else
          response.set_header('X-Shopify-Retry-Invalid-Session-Request', '1')
          head :unauthorized
        end
      end

      def reload_target
        query = request.query_parameters.except('id_token', 'shopify-reload')
        query.empty? ? request.path : "#{request.path}?#{query.sort.to_h.to_query}"
      end

      def allow_shopify_admin_iframe
        response.headers.delete('X-Frame-Options')
        shop = current_client&.shop_domain || params[:shop].to_s
        ancestors = ['https://admin.shopify.com']
        ancestors << "https://#{shop}" if shop.match?(Client::SHOP_DOMAIN_FORMAT)
        response.headers['Content-Security-Policy'] = "frame-ancestors #{ancestors.join(' ')};"
      end

      # Links internos levam shop/host para o bounce funcionar.
      def app_path_for(path)
        query = request.query_parameters.slice('shop', 'host')
        query.empty? ? path : "#{path}#{path.include?('?') ? '&' : '?'}#{query.to_query}"
      end

      def render_saved(message = 'Salvo')
        render json: { message: message, reload: true }
      end

      def render_errors(record)
        render json: { message: record.errors.full_messages.to_sentence }, status: :unprocessable_entity
      end
    end
  end
end
