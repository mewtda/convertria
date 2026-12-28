class ShopifyAuthController < ApplicationController
  # callback precisa ficar público — a Shopify redireciona o navegador do
  # lojista de volta pra cá depois do consentimento, sem cookie de sessão
  # garantido. A segurança dele vem do state assinado (verifier), não de
  # autenticação. auth exige login + ser dono do cliente (ou admin).
  skip_before_action :authenticate_user!, only: [:callback]
  before_action :set_client, only: [:auth]
  before_action :authorize_client_owner!, only: [:auth]

  STATE_EXPIRY = 15.minutes
  SCOPE = 'read_orders,write_orders,read_products,read_checkouts,write_customers'.freeze

  def auth
    shop = params[:shop]

    unless @client.shopify_app_configured?
      return render plain: 'App Shopify não configurado para este cliente.', status: :unprocessable_entity
    end

    state = verifier.generate(@client.id, expires_in: STATE_EXPIRY)

    redirect_to(
      "https://#{shop}/admin/oauth/authorize?client_id=#{@client.shopify_api_key}&scope=#{scope}&redirect_uri=#{shopify_callback_url}&state=#{state}",
      allow_other_host: true
    )
  end

  def callback
    client_id = verifier.verify(params[:state])
    client = Client.find(client_id)

    shop = params[:shop]
    code = params[:code]

    # Token que expira (exigido pelos apps criados a partir de 01/12/2026), renovado pelo Client.
    Shopify::AccessToken.from_code!(client, shop:, code:)

    redirect_to store_integration_path('shopify', client_id: client.id), notice: 'Shopify conectado com sucesso.'
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    render plain: 'Estado inválido na conexão com o Shopify.', status: :unprocessable_entity
  rescue Shopify::AccessToken::Error => e
    Rails.logger.error("[ShopifyAuth] #{e.message}")
    render plain: 'Não foi possível conectar ao Shopify.', status: :unprocessable_entity
  end

  private

  # Editar produtos e responder o frete do checkout só são pedidos às lojas com os módulos que usam isso.
  def scope
    extra = { 'imagens_variacao' => 'write_products', 'frete' => 'write_shipping' }.select { |key, _| @client.shopify_app_module?(key) }
    [SCOPE, *extra.values].join(',')
  end

  def set_client
    @client = Client.find(params[:id])
  end

  def authorize_client_owner!
    return if current_user.admin? || current_user.client_id == @client.id

    redirect_to crm_path, alert: 'Acesso restrito.'
  end

  def verifier
    Rails.application.message_verifier(:shopify_oauth_state)
  end
end
