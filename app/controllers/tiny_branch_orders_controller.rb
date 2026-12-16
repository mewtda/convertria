# Botões da aba "Venda → Compra" das automações personalizadas (CustomAutomations::BranchOrder): a compra sai pela
# rotina; aqui ficam o tentar de novo, a conferência e o ignorar.
class TinyBranchOrdersController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_automation!
  before_action :set_order

  def run
    CustomAutomations::BranchOrder.start(@order)
    back(notice: "Pedido #{@order.sales_order_number}: gerando a ordem de compra.")
  rescue CustomAutomations::BranchOrder::Error => e
    back(alert: e.message)
  end

  def resolve
    CustomAutomations::BranchOrder.resolve(@order, params[:done] == '1', params[:purchase_order_id])
    back(notice: 'Conferência registrada.')
  rescue CustomAutomations::BranchOrder::Error => e
    back(alert: e.message)
  end

  def ignore
    CustomAutomations::BranchOrder.toggle_ignore(@order)
    back(notice: 'Lista atualizada.')
  rescue CustomAutomations::BranchOrder::Error => e
    back(alert: e.message)
  end

  private

  def require_automation!
    return if @client && CustomAutomations::Registry.routines_for(@client).key?(CustomAutomations::BranchOrder::KIND)

    redirect_to custom_automations_path, alert: 'Automação indisponível para este cliente.'
  end

  def set_order
    @order = @client.tiny_branch_orders.find(params[:id])
  end

  def back(**flash) = redirect_to(custom_automations_path(tab: CustomAutomations::BranchOrder::KIND), **flash)
end
