module BuscaFrete
  module App
    class PlansController < BaseController
      def index
        begin
          Billing.sync!(current_client)
        rescue Billing::Error, ShopifyGraphql::Error => e
          Rails.logger.warn("[BuscaFrete] sync de billing falhou: #{e.message}")
        end
        @client = current_client
        @plans = Plans::CATALOG
      end

      def subscribe
        return head(:not_found) unless Plans::CATALOG.key?(params[:plan_key])

        render json: { redirect_top: Billing.subscribe(current_client, params[:plan_key]) }
      rescue Billing::Error, ShopifyGraphql::Error => e
        render json: { message: "Não foi possível iniciar a assinatura: #{e.message}" }, status: :unprocessable_entity
      end
    end
  end
end
