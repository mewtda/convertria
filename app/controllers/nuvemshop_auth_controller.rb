# Conexão de uma loja Nuvemshop pelo app "Mewtda CRM". O botão do cadastro do cliente abre a
# autorização no painel da loja com um state assinado; a Nuvemshop volta para /nuvemshop/callback.
# Quando a instalação parte do link do Portal de Parceiros (sem state), o cliente é achado pelo
# domínio da loja cadastrado no CRM.
class NuvemshopAuthController < ApplicationController
  skip_before_action :authenticate_user!, only: [:callback]
  before_action :set_client, only: [:auth]
  before_action :authorize_client_owner!, only: [:auth]

  STATE_EXPIRY = 15.minutes

  def auth
    if @client.nuvemshop_store_url.blank?
      return redirect_to store_integration_path('nuvemshop', client_id: @client.id), alert: 'Informe o endereço da loja Nuvemshop antes de conectar.'
    end

    state = verifier.generate(@client.id, expires_in: STATE_EXPIRY)
    redirect_to Nuvemshop::Oauth.authorize_url(@client.nuvemshop_store_url, state:), allow_other_host: true
  end

  def callback
    return render plain: 'A Nuvemshop não enviou o código de autorização.', status: :unprocessable_entity if params[:code].blank?

    token = Nuvemshop::Oauth.exchange(params[:code])
    client = client_for(token)
    return render plain: unknown_store_message(token), status: :unprocessable_entity unless client

    client.update!(nuvemshop_store_id: token[:store_id], nuvemshop_access_token: token[:access_token],
                   nuvemshop_connected_at: Time.current)
    Nuvemshop::SyncJob.perform_later(client.id, full: true, webhook_url: nuvemshop_webhooks_url(protocol: 'https'))

    redirect_to store_integration_path('nuvemshop', client_id: client.id), notice: 'Nuvemshop conectada. Pedidos, clientes e produtos estão sendo importados.'
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    render plain: 'O link de conexão com a Nuvemshop expirou. Clique em Conectar de novo em Integrações › Nuvemshop.',
           status: :unprocessable_entity
  rescue Nuvemshop::Oauth::Error, Nuvemshop::Api::Error => e
    render plain: "Não foi possível conectar a Nuvemshop: #{e.message}", status: :unprocessable_entity
  end

  private

  def client_for(token)
    return Client.find_by(id: verifier.verify(params[:state])) if params[:state].present?

    Client.find_by(nuvemshop_store_id: token[:store_id]) || client_by_domain(token)
  end

  def client_by_domain(token)
    store = Nuvemshop::Api.new(store_id: token[:store_id], access_token: token[:access_token]).get('store')
    hosts = [store['original_domain'], *Array(store['domains'])].compact_blank.map(&:downcase)
    hosts.filter_map { |host| Client.find_by(nuvemshop_store_url: host) }.first
  end

  def unknown_store_message(token)
    "Loja Nuvemshop #{token[:store_id]} não está cadastrada em nenhum cliente do CRM. " \
      'Preencha o endereço da loja na aba Nuvemshop do cliente e clique em Conectar.'
  end

  def set_client
    @client = Client.find(params[:id])
  end

  def authorize_client_owner!
    return if current_user.admin? || current_user.client_id == @client.id

    redirect_to crm_path, alert: 'Acesso restrito.'
  end

  def verifier
    Rails.application.message_verifier(:nuvemshop_oauth_state)
  end
end
