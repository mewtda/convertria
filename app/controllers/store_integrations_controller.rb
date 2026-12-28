# Menu Integrações: os cards de cada plataforma e a tela de configuração de cada uma.
# A equipe Mewtda vê a loja escolhida no cabeçalho (ou a do ?client_id=); quem é da loja, a própria loja.
class StoreIntegrationsController < ApplicationController
  before_action :set_client
  before_action :set_integration, only: %i[show update]

  helper_method :client_scope

  TABS = %w[integracoes addons].freeze

  def index
    @tab = params[:aba].presence_in(TABS) || 'integracoes'
    @integrations = StoreIntegration.available_for(current_user)
    @addons = addons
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

  # Aba Addons: os módulos do app Shopify da loja (Client::SHOPIFY_APP_MODULES). Só lojas Shopify com app próprio
  # podem ter; a equipe Mewtda liga e desliga, quem é da loja só vê.
  ADDON_INFO = {
    'pre_venda' => { icon: 'fa-hourglass-half',
                     description: 'Venda peças antes de existirem, com quantidade limitada e aviso de envio na página do produto.' },
    'de_volta_ao_estoque' => { icon: 'fa-bell',
                               description: 'Botão “avise-me” nos esgotados, com quem está esperando e as vendas depois do aviso.' },
    'notas_entrada' => { icon: 'fa-file-import',
                         description: 'Transferências entre as filiais entram sozinhas no Tiny de destino; o estoque é lançado por um botão.' },
    'pedidos_filial' => { icon: 'fa-cart-arrow-down',
                          description: 'Pedido de venda de uma filial para a outra, quando enviado, vira ordem de compra na filial que comprou.' },
    'mushrooms' => { icon: 'fa-ticket',
                     description: 'Cupons das trocas de Mushrooms do portal de assinaturas: brinde de graça e frete grátis com a assinatura.' },
    'tabela_medidas' => { icon: 'fa-ruler',
                          description: 'Tabela de medidas e provador “Descubra seu tamanho” nos produtos, com quem usa e se comprou no tamanho indicado.' },
    'favoritos' => { icon: 'fa-bookmark',
                     description: 'Botão de favoritos nos produtos: os mais favoritados e as clientes com favoritos na conta, e se já compraram.' },
    'imagens_variacao' => { icon: 'fa-images',
                            description: 'A cliente escolhe a cor e a galeria do produto mostra só as fotos daquela cor.' },
    'variantes_colecao' => { icon: 'fa-table-cells-large',
                             description: 'Cada cor do produto aparece como um card próprio nas páginas de coleção.' },
    'frete' => { icon: 'fa-truck-fast',
                 description: 'Frete e prazo dos Correios no produto, no carrinho e no checkout, com taxa de backup.' }
  }.freeze

  def addons
    shopify_app = @client.shopify_app_configured? && @client.shopify_shop_url.present?
    Client::SHOPIFY_APP_MODULES.map do |key, name|
      on = @client.shopify_app_module?(key)
      status = if !shopify_app then 'Só para lojas Shopify'
               elsif on then 'Ativo'
               else 'Desativado'
               end
      { key:, name:, on:, status:, toggle: shopify_app && current_user.admin?, **ADDON_INFO.fetch(key) }
    end
  end

  public

  def toggle_addon
    key = params[:module].presence_in(Client::SHOPIFY_APP_MODULES.keys)
    return head(:forbidden) unless current_user.admin? && key && @client.shopify_app_configured?

    modules = ActiveModel::Type::Boolean.new.cast(params[:active]) ? (@client.shopify_app_modules | [key]) : (@client.shopify_app_modules - [key])
    @client.update!(shopify_app_modules: modules)
    redirect_to store_integrations_path(aba: 'addons', **client_scope),
                notice: "#{Client::SHOPIFY_APP_MODULES[key]} #{modules.include?(key) ? 'ativado' : 'desativado'} no app Shopify da loja."
  end

  private

  # Para a equipe Mewtda o link leva o cliente junto; quem é da loja não precisa.
  def client_scope = current_user.admin? ? { client_id: @client.id } : {}
end
