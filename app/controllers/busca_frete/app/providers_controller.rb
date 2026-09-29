module BuscaFrete
  module App
    class ProvidersController < BaseController
      before_action :check_provider, only: %i[update test]

      def index
        @credentials = ProviderCredential::PROVIDERS.map { current_client.credential_for(_1) }
      end

      def update
        cred = current_client.credential_for(params[:provider])
        cred.enabled = params[:enabled] == 'true'
        cred.environment = params[:environment] if ProviderCredential::ENVIRONMENTS.include?(params[:environment])
        cred.merge_credentials(params.fetch(:credentials, {}).permit(*cred.fields.map { _1[:key] }).to_h)
        cred.save ? render_saved("#{cred.label} salvo") : render_errors(cred)
      end

      def test
        cred = current_client.provider_credentials.find_by(provider: params[:provider])
        return render(json: { message: 'Salve as credenciais antes de testar.' }, status: :unprocessable_entity) unless cred

        ok, message, services = Providers.build(cred).test_connection(origin_cep: current_client.setting.origin_cep.presence || '01001000')
        known = services.map { { 'provider' => _1.provider, 'code' => _1.code, 'name' => _1.name, 'carrier' => _1.carrier } }
        cred.update!(last_test_at: Time.current, last_test_ok: ok, last_test_message: message,
                     known_services: ok ? known : cred.known_services)
        render json: { message: message, reload: true }, status: ok ? :ok : :unprocessable_entity
      end

      private

      def check_provider
        head :not_found unless ProviderCredential::PROVIDERS.include?(params[:provider])
      end
    end
  end
end
