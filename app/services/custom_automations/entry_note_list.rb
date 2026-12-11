module CustomAutomations
  # Lista de Notas de Entrada da tela (CRM e app Shopify): filtro pela data de emissão da nota (últimos dias ou um mês)
  # e páginas de PER_PAGE, da mais recente para a mais antiga. Por padrão mostra todas, para nenhuma pendente sumir.
  class EntryNoteList
    PER_PAGE = 20
    DEFAULT = 'all'.freeze
    PRESETS = { 'all' => 'Todas', '7d' => 'Últimos 7 dias', '30d' => 'Últimos 30 dias', '90d' => 'Últimos 90 dias' }.freeze
    MONTH = /\A(\d{4})-(\d{2})\z/

    attr_reader :period, :page, :pages, :total

    def initialize(client, params, today: Time.zone.today)
      @client = client
      @today = today
      @period = params[:periodo].to_s.presence_in(period_options.keys) || DEFAULT
      @total = filtered.count
      @pages = [(@total.to_f / PER_PAGE).ceil, 1].max
      @page = params[:pagina].to_i.clamp(1, @pages)
    end

    def notes
      filtered.includes(:source_account, :tiny_account).recent.offset((page - 1) * PER_PAGE).limit(PER_PAGE).to_a
    end

    def period_label = period_options[period]

    # Presets e os meses que têm nota, do mais recente para o mais antigo.
    def period_options
      @period_options ||= PRESETS.merge(months.to_h { |m| [m.strftime('%Y-%m'), I18n.l(m, format: '%B de %Y')] })
    end

    private

    def scope = @client.tiny_entry_notes.visible

    def filtered
      range = date_range
      range ? scope.where(issued_at: range) : scope
    end

    def date_range
      case period
      when '7d', '30d', '90d' then (@today - (period.to_i - 1)).beginning_of_day..@today.end_of_day
      when MONTH then Date.new(Regexp.last_match(1).to_i, Regexp.last_match(2).to_i).then { |m| m.beginning_of_day..m.end_of_month.end_of_day }
      end
    end

    def months
      scope.where.not(issued_at: nil).pluck(:issued_at).map { |t| t.in_time_zone.to_date.beginning_of_month }.uniq.sort.reverse
    end
  end
end
