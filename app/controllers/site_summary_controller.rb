# Tela inicial do CRM: resumo de vendas x anúncios do período (Sales::SiteSummary).
class SiteSummaryController < ApplicationController
  include ClientScoped

  before_action :set_client

  def index
    return unless @client

    @summary = Sales::SiteSummary.new(client: @client, preset: params[:p], from: params[:de], to: params[:ate])
  end
end
