module Shopify
  # Início do app da loja: os módulos ligados para ela (Client#shopify_app_modules).
  class AppController < AppBaseController
    skip_before_action :set_client, only: :legacy

    def show; end

    # O App URL antigo (/shopify/app?shop=...) leva para o endereço do cliente, com os mesmos parâmetros.
    def legacy
      client = ::Client.find_by(shopify_shop_url: params[:shop].to_s.presence || '-')
      return render plain: 'Abra o app pelo admin da Shopify.', status: :not_found unless client&.slug

      redirect_to shopify_app_path(client_slug: client.slug, **request.query_parameters.symbolize_keys)
    end
  end
end
