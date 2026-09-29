module BuscaFrete
  module App
    # Página mínima com App Bridge: ele recarrega `shopify-reload` com um id_token novo.
    class BounceController < BaseController
      skip_before_action :authenticate_shop!
      layout false

      def show; end
    end
  end
end
