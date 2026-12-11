module Shopify
  # Módulo "Notas de Entrada" do app da loja: a mesma conferência da aba das automações personalizadas do CRM
  # (CustomAutomations::EntryNote), com os dados por fetch e o session token da App Bridge.
  class EntryNotesController < AppBaseController
    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('notas_entrada') }
    before_action :set_note, only: %i[run resolve ignore stock_posted]

    def page; end

    def data
      entry = CustomAutomations::EntryNote
      setting = CustomAutomationSetting.find_by(client: @client, kind: entry::KIND)&.settings || {}
      list = CustomAutomations::EntryNoteList.new(@client, params.permit(:periodo, :pagina))
      render json: { natureza: entry::NATUREZA, labels: entry::STEP_LABELS, confirms: entry::CONFIRMS, auto_stock: entry.auto_stock?(@client),
                     started_at: setting['started_at'], refreshed_at: setting['refreshed_at'], last_error: setting['last_error'],
                     period: { key: list.period, label: list.period_label, options: list.period_options },
                     page: list.page, pages: list.pages, total: list.total,
                     notes: list.notes.map { |n| entry.as_json(n) } }
    end

    def run
      CustomAutomations::EntryNote.start(@note, params[:step].to_s, create_conflicts: ActiveModel::Type::Boolean.new.cast(params[:create_conflicts]))
      render json: { message: "Nota #{@note.number}: #{@note.reload.status_label.downcase}." }
    rescue CustomAutomations::EntryNote::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def resolve
      CustomAutomations::EntryNote.resolve(@note, ActiveModel::Type::Boolean.new.cast(params[:done]), params[:note_id])
      render json: { message: 'Conferência registrada.' }
    rescue CustomAutomations::EntryNote::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def ignore
      CustomAutomations::EntryNote.toggle_ignore(@note)
      render json: { message: 'Lista atualizada.' }
    rescue CustomAutomations::EntryNote::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def auto_stock
      on = CustomAutomations::EntryNote.toggle_auto_stock(@client)
      render json: { auto_stock: on, message: on ? 'Lançamento automático do estoque ligado.' : 'Lançamento automático do estoque desligado.' }
    end

    def stock_posted
      CustomAutomations::EntryNote.mark_stock_posted(@note)
      render json: { message: "Nota #{@note.number}: concluída (estoque já lançado)." }
    rescue CustomAutomations::EntryNote::Error => e
      render json: { error: e.message }, status: :unprocessable_entity
    end

    private

    def set_note
      @note = @client.tiny_entry_notes.visible.find_by(id: params[:id]) or render(json: { error: 'Nota não encontrada.' }, status: :not_found)
    end
  end
end
