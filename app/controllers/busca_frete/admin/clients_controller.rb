module BuscaFrete
  module Admin
    class ClientsController < ::ApplicationController
      before_action :require_admin!
      before_action :set_client, only: %i[show create_custom_plan sync]

      def index
        @clients = Client.order(created_at: :desc)
      end

      def show
        @attempts = @client.quote_attempts.recent.includes(:provider_results).limit(100)
        @custom_plans = @client.custom_plans.order(created_at: :desc)
        @outcomes = @client.quote_attempts.where('created_at >= ?', @client.cycle_started_at || 30.days.ago).group(:outcome).count
      end

      def create_custom_plan
        plan = @client.custom_plans.new(quota_limit: params[:quota_limit].to_s.delete('.').to_i,
                                        price_usd: App::RulesController.decimal(params[:price_usd]),
                                        created_by_user_id: current_user.id)
        if plan.save
          Billing.subscribe_custom(plan)
          redirect_to busca_frete_admin_client_path(@client), notice: 'Pacote criado. O lojista vê o botão de aprovação no Início do app; o link também está abaixo.'
        else
          redirect_to busca_frete_admin_client_path(@client), alert: plan.errors.full_messages.to_sentence
        end
      rescue Billing::Error, ShopifyGraphql::Error => e
        redirect_to busca_frete_admin_client_path(@client), alert: "Shopify recusou: #{e.message}"
      end

      def sync
        Billing.sync!(@client)
        redirect_to busca_frete_admin_client_path(@client), notice: 'Sincronizado com a Shopify.'
      rescue Billing::Error, ShopifyGraphql::Error => e
        redirect_to busca_frete_admin_client_path(@client), alert: e.message
      end

      private

      def set_client
        @client = Client.find(params[:id])
      end
    end
  end
end
