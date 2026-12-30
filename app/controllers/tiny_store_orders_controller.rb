# Botões da aba "Pedidos Belvedere" das automações personalizadas (CustomAutomations::StoreOrder).
class TinyStoreOrdersController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_automation!
  before_action :set_order

  def run
    review = params[:review] == '1'
    CustomAutomations::StoreOrder.start(@order, review:)
    back(notice: "Pedido #{@order.shopify_order_name}: #{review ? 'criando na 02, sem emitir a nota' : 'passando para a 02'}.")
  rescue CustomAutomations::StoreOrder::Error => e
    back(alert: e.message)
  end

  def ignore
    CustomAutomations::StoreOrder.toggle_ignore(@order)
    back(notice: 'Lista atualizada.')
  rescue CustomAutomations::StoreOrder::Error => e
    back(alert: e.message)
  end

  private

  def require_automation!
    return if @client && CustomAutomations::Registry.routines_for(@client).key?(CustomAutomations::StoreOrder::KIND)

    redirect_to custom_automations_path, alert: 'Automação indisponível para este cliente.'
  end

  def set_order
    @order = @client.tiny_store_orders.find(params[:id])
  end

  def back(**flash) = redirect_to(custom_automations_path(tab: CustomAutomations::StoreOrder::KIND), **flash)
end
