# Menu Integrações: os cards de cada plataforma e a tela de configuração de cada uma.
# A equipe Mewtda vê a loja escolhida no cabeçalho (ou a do ?client_id=); quem é da loja, a própria loja.
class StoreIntegrationsController < ApplicationController
  before_action :set_client
  before_action :set_integration, only: %i[show update]

  helper_method :client_scope

  def index
    @integrations = StoreIntegration.available_for(current_user)
  end

  def show; end

  def update
    attrs = params.fetch(:client, {}).permit(*@integration.permitted_fields(current_user))
    StoreIntegration::SECRET_FIELDS.each { |secret| attrs.delete(secret) if attrs.key?(secret) && attrs[secret].blank? }

    if @client.update(attrs)
      return redirect_to(connect_url) if params[:connect].present? && connect_url

      redirect_to store_integration_path(@integration, **client_scope), notice: "#{@integration.name}: configurações salvas."
    else
      render :show, status: :unprocessable_entity
    end
  end

  private

  def set_client
    @client = if current_user.admin?
                Client.find_by(id: params[:client_id].presence || session[:selected_client_id])
              else
                current_user.client
              end
    return if @client

    if current_user.admin?
      redirect_to clients_path, alert: 'Escolha um cliente para ver as integrações.'
    else
      redirect_to crm_path, alert: 'Você não está vinculado a nenhum cliente.'
    end
  end

  def set_integration
    @integration = StoreIntegration.find_for(current_user, params[:provider])
    raise ActionController::RoutingError, 'Integração não encontrada' unless @integration
  end

  # Botão "Salvar e conectar": depois de salvar, abre a autorização da plataforma (quando dá para abrir).
  def connect_url
    case @integration.key
    when 'shopify'
      client_shopify_auth_path(@client, shop: @client.shopify_shop_url) if @client.shopify_app_configured? && @client.shopify_shop_url.present?
    when 'nuvemshop'
      client_nuvemshop_auth_path(@client) if @client.nuvemshop_store_url.present? && Nuvemshop::Oauth.configured?
    when 'google'
      client_google_ads_connect_path(@client)
    end
  end

  # Para a equipe Mewtda o link leva o cliente junto; quem é da loja não precisa.
  def client_scope = current_user.admin? ? { client_id: @client.id } : {}
end
