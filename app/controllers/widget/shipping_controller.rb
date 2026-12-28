module Widget
  # Cotação de frete do widget na página de produto e no carrinho (assets/convertria-frete.js no tema da loja).
  class ShippingController < ApplicationController
    skip_before_action :authenticate_user!, :redirect_affiliate_to_events!
    protect_from_forgery with: :null_session

    rate_limit to: 30, within: 1.minute, with: -> { head :too_many_requests }

    before_action :set_setting

    def quote
      result = Shipping::Quote.new(@setting, cep: params[:cep], items: params[:items], source: params[:source] == 'cart' ? 'cart' : 'product').call
      return render(json: { error: 'CEP inválido.' }, status: :unprocessable_entity) if result.outcome == 'invalid_cep'
      return render(json: { error: 'Não encontramos este CEP.' }, status: :unprocessable_entity) if result.outcome == 'cep_not_found'

      render json: { address: result.address, backup: result.backup?,
                     options: result.options.map { |o| o.slice(:name, :price, :delivery_label) } }
    rescue BuscaFrete::PackageBuilder::InvalidItems
      render json: { error: 'Não foi possível ler os produtos.' }, status: :unprocessable_entity
    end

    private

    def set_setting
      @setting = ShippingSetting.where(widget_active: true).find_by(public_token: params[:token].to_s)
      return head(:not_found) unless @setting&.client&.shopify_app_module?('frete')

      # Há navegador que não manda o Origin; nesse caso vale o Referer.
      head :forbidden unless @setting.client.storefront_origin?(request.origin.presence || request.referer)
    end
  end
end
