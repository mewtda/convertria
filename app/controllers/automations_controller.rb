class AutomationsController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_client!

  def index
    @tracking_automation = @client.automations.find_by(kind: :shipping_tracking)
    @cashback_automation = @client.automations.find_by(kind: :cashback)
    @cart_recovery_automation = @client.automations.find_by(kind: :cart_recovery)
    @order_confirmation_automation = @client.automations.find_by(kind: :order_confirmation)
  end

  def edit_tracking
    @automation = tracking_automation
  end

  def update_tracking
    @automation = tracking_automation
    if @automation.update(tracking_params)
      redirect_to automations_path, notice: 'Automação de rastreio salva com sucesso.'
    else
      render :edit_tracking, status: :unprocessable_entity
    end
  end

  def edit_cashback
    @automation = cashback_automation
  end

  def update_cashback
    @automation = cashback_automation
    if @automation.update(cashback_params)
      redirect_to automations_path, notice: 'Automação de cashback salva com sucesso.'
    else
      render :edit_cashback, status: :unprocessable_entity
    end
  end

  def edit_cart_recovery
    @automation = cart_recovery_automation
    load_cart_recovery_report
  end

  def update_cart_recovery
    @automation = cart_recovery_automation
    if @automation.update(cart_recovery_params)
      tab = %w[geral mensagens].include?(params[:tab]) ? params[:tab] : 'geral'
      redirect_to edit_cart_recovery_automation_path(anchor: tab), notice: 'Automação de recuperação de carrinho salva.'
    else
      load_cart_recovery_report
      render :edit_cart_recovery, status: :unprocessable_entity
    end
  end

  # Endereço antigo da fila: agora é a aba Checkouts da tela da automação, com os mesmos filtros.
  def cart_recovery_data
    redirect_to edit_cart_recovery_automation_path(cart_recovery_filter_params.merge(tab: 'checkouts'))
  end

  # Reenvia a mensagem (o modelo aprovado da automação) para um checkout, mesmo que já tenha recebido.
  def resend_cart_recovery
    back = edit_cart_recovery_automation_path(cart_recovery_filter_params.merge(tab: 'checkouts'))
    checkout = @client.abandoned_checkouts.friendly.find(params[:id])
    template = @client.automations.find_by(kind: :cart_recovery)&.whatsapp_template

    unless template&.approved? && @client.whatsapp_ready?
      return redirect_to back, alert: 'Configure a API Oficial e escolha um modelo aprovado antes de reenviar.'
    end

    SendCartRecoveryTemplateJob.perform_later(checkout.id, true)
    redirect_to back, notice: 'Reenvio agendado com sucesso.'
  rescue ActiveRecord::RecordNotFound
    redirect_to back, alert: 'Checkout não encontrado.'
  end

  private

  # Período do relatório: 7, 30 (padrão) ou 90 dias, ou um intervalo de datas (de/até, sem period).
  # Os filtros de status, busca, cupom e ordem valem só para a lista de checkouts.
  def load_cart_recovery_report
    @filters = cart_recovery_filter_params
    @from_date = parse_date(params[:from])
    @to_date = parse_date(params[:to])
    if params[:period].blank? && @from_date && @to_date && @from_date <= @to_date
      @period = 'custom'
      from = @from_date.beginning_of_day
      to = @to_date.end_of_day
    else
      @period = CartRecovery::Report::PERIODS.include?(params[:period].to_i) ? params[:period].to_i : 30
      from = (@period - 1).days.ago.beginning_of_day
      to = Time.current
    end
    @report = CartRecovery::Report.new(@client, from:, to:)
    previous_span = to - from
    @previous = CartRecovery::Report.new(@client, from: from - previous_span, to: from).summary
    @list = @report.filter(status: params[:status], q: params[:q], coupon: params[:coupon], clicked: params[:clicked],
                           sort: params[:sort])
                   .paginate(page: params[:page], per_page: 25)
  end

  def cart_recovery_filter_params
    params.permit(:period, :from, :to, :status, :q, :coupon, :clicked, :sort, :page).to_h.compact_blank
  end

  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue Date::Error
    nil
  end

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  # Só existe uma automação de rastreio por cliente — carrega a existente ou
  # prepara uma nova com valores padrão, sem persistir ainda.
  def tracking_automation
    @client.automations.find_or_initialize_by(kind: :shipping_tracking) do |c|
      c.name = 'Notificação de Rastreio'
      c.start_date = Date.current
      c.end_date = Date.current + 1.year
      c.max_sends = 3
      c.interval_days = 4
    end
  end

  def tracking_params
    params.require(:automation)
          .permit(:name, :message, :start_date, :end_date, :active, :max_sends, :interval_days)
          .merge(kind: :shipping_tracking)
  end

  # Idem, mas pra automação de cashback.
  def cashback_automation
    @client.automations.find_or_initialize_by(kind: :cashback) do |c|
      c.name = 'Cashback'
      c.start_date = Date.current
      c.end_date = Date.current + 1.year
      c.days_after_purchase = 7
    end
  end

  def cashback_params
    params.require(:automation)
          .permit(:name, :message, :start_date, :end_date, :active, :days_after_purchase)
          .merge(kind: :cashback)
  end

  # Idem, mas pra automação de recuperação de carrinho.
  def cart_recovery_automation
    @client.automations.find_or_initialize_by(kind: :cart_recovery) do |c|
      c.name = 'Recuperação de Carrinho'
      c.start_date = Date.current
      c.end_date = Date.current + 1.year
      c.send_delay_minutes = 60
    end
  end

  def cart_recovery_params
    params.require(:automation)
          .permit(
            :name, :start_date, :end_date, :active, :send_delay_minutes,
            :include_coupon, :coupon_code, :test_phone, :no_end_date, :whatsapp_template_id
          )
          .merge(kind: :cart_recovery)
  end
end
