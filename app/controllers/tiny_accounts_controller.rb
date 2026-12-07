# Contas do Tiny de um cliente (aba Tiny do cadastro): token da API v2 e conexão OAuth da API v3. Só admin.
class TinyAccountsController < ApplicationController
  STATE_EXPIRY = 15.minutes

  before_action :require_admin!
  before_action :set_client, except: :callback
  before_action :set_account, only: %i[edit update destroy connect]

  def new
    @account = @client.tiny_accounts.new
  end

  def create
    @account = @client.tiny_accounts.new(account_params)
    @account.save ? redirect_to(tab_path(@client), notice: 'Conta do Tiny adicionada.') : render(:new, status: :unprocessable_entity)
  end

  def edit; end

  def update
    # Segredo em branco no formulário = manter o atual.
    attributes = account_params.reject { |key, value| TinyAccount::SECRETS.include?(key.to_sym) && value.blank? }
    @account.update(attributes) ? redirect_to(tab_path(@client), notice: 'Conta do Tiny salva.') : render(:edit, status: :unprocessable_entity)
  end

  def destroy
    @account.destroy!
    redirect_to tab_path(@client), notice: 'Conta do Tiny removida.'
  end

  def connect
    return redirect_to(tab_path(@client), alert: 'Preencha o Client ID e o Client Secret antes de conectar.') unless @account.app_configured?

    state = verifier.generate([@account.id, current_user.id], expires_in: STATE_EXPIRY)
    redirect_to Tiny::Oauth.new(@account).authorize_url(redirect_uri: tiny_callback_url, state:), allow_other_host: true
  end

  def callback
    account_id, user_id = verifier.verify(params[:state].to_s)
    raise ActiveSupport::MessageVerifier::InvalidSignature unless user_id == current_user.id

    account = TinyAccount.find(account_id)
    return redirect_to(tab_path(account.client), alert: 'O Tiny não autorizou a conexão.') if params[:code].blank?

    Tiny::Oauth.new(account).connect!(code: params[:code].to_s, redirect_uri: tiny_callback_url)
    redirect_to tab_path(account.client), notice: "#{account.name} conectada ao Tiny."
  rescue Tiny::Oauth::Error => e
    redirect_to tab_path(account.client), alert: e.message
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    redirect_to clients_path, alert: 'Pedido de conexão com o Tiny inválido ou vencido. Tente de novo.'
  end

  private

  def set_client
    @client = Client.find(params[:client_id])
  end

  def set_account
    @account = @client.tiny_accounts.find(params[:id])
  end

  def account_params
    params.require(:tiny_account).permit(:name, :cnpj, :api_token, :app_client_id, :app_client_secret)
  end

  def tab_path(client) = store_integration_path('tiny', client_id: client.id)
  def verifier = Rails.application.message_verifier(:tiny_oauth_state)
end
