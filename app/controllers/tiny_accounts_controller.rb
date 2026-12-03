# Contas do Tiny de um cliente (aba Tiny do cadastro), com o token da API v2. Só admin.
class TinyAccountsController < ApplicationController
  before_action :require_admin!
  before_action :set_client
  before_action :set_account, only: %i[edit update destroy]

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

  private

  def set_client
    @client = Client.find(params[:client_id])
  end

  def set_account
    @account = @client.tiny_accounts.find(params[:id])
  end

  def account_params
    params.require(:tiny_account).permit(:name, :cnpj, :api_token)
  end

  def tab_path(client) = edit_client_path(client, anchor: 'tiny')
end
