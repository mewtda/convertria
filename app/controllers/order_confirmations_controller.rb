# Automação "Notificação de pedido confirmado": configuração das mensagens e relatório dos envios.
class OrderConfirmationsController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_client!

  def edit
    @automation = automation
    load_report
  end

  def update
    @automation = automation
    if @automation.update(automation_params)
      tab = %w[geral mensagens].include?(params[:tab]) ? params[:tab] : 'geral'
      redirect_to edit_order_confirmation_automation_path(anchor: tab), notice: 'Automação de pedido confirmado salva.'
    else
      load_report
      render :edit, status: :unprocessable_entity
    end
  end

  def export
    load_report
    sheet = Spreadsheets::OrderConfirmationDeliveries.new(@deliveries)
    send_data sheet.to_xlsx, filename: sheet.filename, type: sheet.content_type
  end

  # Tenta de novo um envio que falhou ou expirou.
  def resend
    back = edit_order_confirmation_automation_path(filter_params.merge(tab: 'envios'))
    delivery = @client.order_confirmation_deliveries.find_by(id: params[:id])
    return redirect_to back, alert: 'Este envio não pode ser refeito.' unless delivery&.resendable?

    delivery.update!(status: 'pending', scheduled_at: Time.current, error_message: nil, delivered_at: nil)
    OrderConfirmations::SendJob.perform_later(delivery.id, true)
    redirect_to back, notice: 'Reenvio agendado.'
  end

  private

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  # Uma por loja. A nova já vem com uma notificação de WhatsApp sem modelo, desligada até alguém revisar e ativar.
  def automation
    @client.automations.find_by(kind: :order_confirmation) || new_automation
  end

  def new_automation
    record = @client.automations.new(kind: :order_confirmation, name: 'Notificação de pedido confirmado', active: false,
                                     start_date: Date.current, no_end_date: true)
    if action_name == 'edit'
      record.order_confirmation_messages.build(delay_minutes: 1)
    end
    record
  end

  def automation_params
    params.require(:automation).permit(
      :name, :active, :start_date, :end_date, :no_end_date, :test_phone,
      order_confirmation_messages_attributes: %i[id delay_minutes whatsapp_template_id _destroy]
    )
  end

  def load_report
    @filters = filter_params
    @from_date = parse_date(params[:from])
    @to_date = parse_date(params[:to])
    if params[:period].blank? && @from_date && @to_date && @from_date <= @to_date
      @period = 'custom'
      from = @from_date.beginning_of_day
      to = @to_date.end_of_day
    else
      @period = OrderConfirmations::Report::PERIODS.include?(params[:period].to_i) ? params[:period].to_i : 30
      from = (@period - 1).days.ago.beginning_of_day
      to = Time.current
    end
    @report = OrderConfirmations::Report.new(@client, from:, to:)
    @deliveries = @report.filter(status: params[:status], q: params[:q])
    @list = @deliveries.paginate(page: params[:page], per_page: 25)
  end

  def filter_params
    params.permit(:period, :from, :to, :status, :q, :page).to_h.compact_blank
  end

  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue Date::Error
    nil
  end
end
