# Botões da aba "Compra → 03" das automações personalizadas.
class TinyTransfersController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_automation!
  before_action :set_transfer, except: :create

  def create
    parsed = CustomAutomations::PurchaseLines.new(params[:lines])
    number = params[:order_number].to_s.strip
    transfer = @client.tiny_transfers.new(tiny_order_id: number, order_number: number, order_date: params[:order_date],
                                          supplier: params[:supplier].to_s.strip.presence, lines: parsed.lines,
                                          order_total: parsed.lines.sum { |l| l['quantity'].to_d * l['unit_value'].to_d })
    errors = parsed.errors.first(5)
    errors << 'Esta ordem já está na lista.' if number.present? && @client.tiny_transfers.exists?(order_number: number)
    errors += transfer.errors.map { |e| "#{{ tiny_order_id: 'Número da ordem', order_date: 'Data' }[e.attribute]} #{e.message}" } unless transfer.valid?
    return back(alert: errors.join(' ')) if errors.any?

    transfer.save!
    back(notice: "Ordem #{number} adicionada com #{parsed.lines.size} itens. Nenhuma nota foi criada ainda.")
  rescue ActiveRecord::RecordNotUnique
    back(alert: 'Esta ordem já está na lista.')
  end

  # Só antes de começar: depois que existe nota, a linha é o registro dela.
  def destroy
    deleted = TinyTransfer.where(id: @transfer.id, status: %w[pending ignored], out_note_id: nil).delete_all
    deleted == 1 ? back(notice: 'Ordem removida da lista.') : back(alert: 'Só dá para remover ordem que ainda não começou.')
  end

  def run
    step = params[:step].to_s
    return back(alert: 'Passo inválido.') unless TinyTransfer::STEPS.key?(step)
    return back(alert: 'Esta ordem já mudou de situação. Confira a lista.') unless @transfer.claim!(step)

    CustomAutomations::PurchaseTransferJob.perform_later(@transfer.id, step)
    back(notice: "Ordem #{@transfer.order_number}: #{@transfer.status_label.downcase}.")
  end

  def ignore
    from, to = @transfer.status == 'ignored' ? %w[ignored pending] : %w[pending ignored]
    changed = TinyTransfer.where(id: @transfer.id, status: from).update_all(status: to, updated_at: Time.current)
    changed == 1 ? back(notice: 'Lista atualizada.') : back(alert: 'Só dá para ignorar ordem que ainda não começou.')
  end

  # Alguém conferiu no Tiny se o passo sem resposta foi feito. Feito: informa o id da nota. Não feito: libera de novo.
  def resolve
    done = params[:done] == '1'
    note_id = params[:note_id].to_s[/\A\d+\z/]
    return back(alert: 'Informe o id da nota no Tiny (só números).') if done && @transfer.status != 'check_posting' && note_id.nil?

    attributes = case [@transfer.status, done]
                 when ['check_creating', true] then { status: 'created', out_note_id: note_id }
                 when ['check_creating', false] then { status: 'pending' }
                 when ['check_importing', true] then { status: 'imported', in_note_id: note_id }
                 when ['check_importing', false] then { status: 'emitted' }
                 when ['check_posting', true] then { status: 'completed', stock_posted_at: Time.current }
                 when ['check_posting', false] then { status: 'imported' }
                 end
    return back(alert: 'Esta ordem não está em conferência.') if attributes.nil?

    changed = TinyTransfer.where(id: @transfer.id, status: @transfer.status).update_all(attributes.merge(error_message: nil, updated_at: Time.current))
    CustomAutomations::PurchaseTransferStockJob.schedule(@transfer) if changed == 1 && attributes[:status] == 'completed'
    back(notice: 'Conferência registrada.')
  end

  def check_stock
    return back(alert: 'Ainda não há itens para conferir.') if @transfer.items.empty?

    CustomAutomations::PurchaseTransferStockJob.perform_later(@transfer.id)
    back(notice: 'Relendo o estoque no Tiny e na Shopify. Atualize a página em instantes.')
  end

  private

  def require_automation!
    return if @client && CustomAutomations::Registry.routines_for(@client).key?(CustomAutomations::PurchaseTransfer::KIND)

    redirect_to custom_automations_path, alert: 'Automação indisponível para este cliente.'
  end

  def set_transfer
    @transfer = @client.tiny_transfers.find(params[:id])
  end

  def back(**flash) = redirect_to(custom_automations_path(tab: CustomAutomations::PurchaseTransfer::KIND), **flash)
end
