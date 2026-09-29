module BuscaFrete
  # Chamado pela vitrine via App Proxy (/apps/busca-frete/*), assinado pela Shopify.
  class ProxyController < ActionController::Base
    skip_forgery_protection

    before_action :verify_signature!
    before_action :load_client

    def quote
      result = QuoteService.call(client: @client, params: { origin: params[:origin], cep: params[:cep], items: params[:items] },
                                 visitor: visitor_id)
      render json: result.body, status: result.status
    end

    def settings
      setting = @client.setting
      render json: {
        active: @client.serving? && setting.origin_cep.present? && @client.provider_credentials.enabled.exists?,
        include_cart_on_product: setting.include_cart_on_product,
        drawer: {
          title: setting.drawer_title, button_text: setting.drawer_button_text,
          primary_color: setting.drawer_primary_color, text_color: setting.drawer_text_color,
          border_radius: setting.drawer_border_radius
        }
      }
    end

    private

    def verify_signature!
      head :unauthorized unless ProxySignature.valid?(request.query_parameters)
    end

    def load_client
      @client = Client.find_by(shop_domain: request.query_parameters['shop'])
      render json: { hidden: true }, status: :not_found unless @client
    end

    # O App Proxy chega pelos IPs da Shopify; o navegador manda um id próprio.
    def visitor_id
      vid = params[:vid].to_s
      vid.match?(/\A[\w-]{8,64}\z/) ? vid : request.remote_ip
    end
  end
end
