module BuscaFrete
  module App
    class AttemptsController < BaseController
      def index
        scope = current_client.quote_attempts.recent
        scope = scope.where(outcome: params[:outcome]) if QuoteAttempt::OUTCOMES.include?(params[:outcome])
        scope = scope.where(origin: params[:origin]) if QuoteAttempt::ORIGINS.include?(params[:origin])
        scope = scope.where(destination_cep: params[:cep].gsub(/\D/, '')) if params[:cep].present?
        @attempts = scope.paginate(page: params[:page], per_page: 50)
      end

      def show
        @attempt = current_client.quote_attempts.find_by(id: params[:id])
        head :not_found unless @attempt
      end
    end
  end
end
