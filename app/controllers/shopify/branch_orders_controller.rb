module Shopify
  # Módulo "Venda entre filiais" do app da loja: a mesma lista da aba "Venda → Compra" das automações personalizadas
  # do CRM (CustomAutomations::BranchOrder), com os dados por fetch e o session token da App Bridge.
  class BranchOrdersController < AppBaseController
    PER_PAGE = 20

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('pedidos_filial') }
    before_action :set_order, only: %i[run resolve ignore]

    def page; end

    def data
      kind = CustomAutomations::BranchOrder::KIND
      setting = CustomAutomationSetting.find_by(client: @client, kind:)
      scope = @client.tiny_branch_orders
      pages = [(scope.count.to_f / PER_PAGE).ceil, 1].max
      page = params[:pagina].to_i.clamp(1, pages)
      orders = scope.includes(:source_account, :tiny_account).recent.offset((page - 1) * PER_PAGE).limit(PER_PAGE)
      render json: { enabled: setting.nil? || setting.enabled?(default: true), refreshed_at: setting&.settings&.dig('refreshed_at'),
                     last_error: setting&.settings&.dig('last_error'), since: CustomAutomations::BranchOrder::START_DATE,
                     webhooks: @client.tiny_accounts.order(:name).map { |a| { name: a.name, url: tiny_webhook_url(token: CustomAutomations::BranchOrder.webhook_token(a)) } },
                     page:, pages:, total: scope.count, orders: orders.map { |o| CustomAutomations::BranchOrder.as_json(o) } }
    end

    def toggle
      setting = CustomAutomationSetting.for(@client, CustomAutomations::BranchOrder::KIND)
      setting.enabled = !setting.enabled?(default: true)
      setting.save!
      render json: { enabled: setting.enabled?, message: setting.enabled? ? 'Rotina ligada.' : 'Rotina desligada.' }
    end

    def refresh
      CustomAutomations::RoutineJob.perform_later(CustomAutomations::BranchOrder::KIND, @client.id, true)
      render json: { message: 'Verificando os pedidos agora.' }
    end

    def run
      CustomAutomations::BranchOrder.start(@order)
      render json: { message: "Pedido #{@order.sales_order_number}: gerando a ordem de compra." }
    rescue CustomAutomations::BranchOrder::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def resolve
      CustomAutomations::BranchOrder.resolve(@order, ActiveModel::Type::Boolean.new.cast(params[:done]), params[:purchase_order_id])
      render json: { message: 'Conferência registrada.' }
    rescue CustomAutomations::BranchOrder::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def ignore
      CustomAutomations::BranchOrder.toggle_ignore(@order)
      render json: { message: 'Lista atualizada.' }
    rescue CustomAutomations::BranchOrder::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    private

    def set_order
      @order = @client.tiny_branch_orders.find_by(id: params[:id]) or render(json: { error: 'Pedido não encontrado.' }, status: :not_found)
    end
  end
end
