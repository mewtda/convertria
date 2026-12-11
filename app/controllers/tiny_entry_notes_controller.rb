# Botões da aba "Notas de Entrada" das automações personalizadas (CustomAutomations::EntryNote). A entrada é feita
# pela rotina; aqui ficam o estoque, as conferências e o que a rotina não resolveu sozinha.
class TinyEntryNotesController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_automation!
  before_action :set_note, except: :auto_stock

  def run
    CustomAutomations::EntryNote.start(@note, params[:step].to_s, create_conflicts: params[:create_conflicts] == '1')
    back(notice: "Nota #{@note.number}: #{@note.reload.status_label.downcase}.")
  rescue CustomAutomations::EntryNote::Error => e
    back(alert: e.message)
  end

  def resolve
    CustomAutomations::EntryNote.resolve(@note, params[:done] == '1', params[:note_id])
    back(notice: 'Conferência registrada.')
  rescue CustomAutomations::EntryNote::Error => e
    back(alert: e.message)
  end

  def ignore
    CustomAutomations::EntryNote.toggle_ignore(@note)
    back(notice: 'Lista atualizada.')
  rescue CustomAutomations::EntryNote::Error => e
    back(alert: e.message)
  end

  def auto_stock
    on = CustomAutomations::EntryNote.toggle_auto_stock(@client)
    back(notice: on ? 'Lançamento automático do estoque ligado.' : 'Lançamento automático do estoque desligado.')
  end

  def stock_posted
    CustomAutomations::EntryNote.mark_stock_posted(@note)
    back(notice: "Nota #{@note.number}: concluída (estoque já lançado).")
  rescue CustomAutomations::EntryNote::Error => e
    back(alert: e.message)
  end

  private

  def require_automation!
    return if @client && CustomAutomations::Registry.routines_for(@client).key?(CustomAutomations::EntryNote::KIND)

    redirect_to custom_automations_path, alert: 'Automação indisponível para este cliente.'
  end

  def set_note
    @note = @client.tiny_entry_notes.find(params[:id])
  end

  def back(**flash) = redirect_to(custom_automations_path(tab: CustomAutomations::EntryNote::KIND), **flash)
end
