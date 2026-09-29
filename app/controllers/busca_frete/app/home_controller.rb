module BuscaFrete
  module App
    class HomeController < BaseController
      def show
        sync_billing_if_needed
        return redirect_to(app_path_for(busca_frete_app_plans_path)) if current_client.status == 'pending_plan'

        @client = current_client
        @setting = @client.setting
        @enabled_providers = @client.provider_credentials.enabled.to_a
        @origins_seen = @client.quote_attempts.where(outcome: %w[success no_options cache_hit]).distinct.pluck(:origin)
        @recent = @client.quote_attempts.recent.limit(20)
        @pending_custom = @client.custom_plans.where(status: 'offered').where.not(confirmation_url: nil).last
      end

      private

      def sync_billing_if_needed
        stale = current_client.status.in?(%w[pending_plan frozen]) || current_client.cycle_ends_at&.past?
        Billing.sync!(current_client) if stale
      rescue Billing::Error, ShopifyGraphql::Error => e
        Rails.logger.warn("[BuscaFrete] sync de billing falhou: #{e.message}")
      end
    end
  end
end
