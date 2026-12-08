module Spreadsheets
  # De volta ao estoque no app Shopify: uma planilha por aba do relatório, ou a completa com todas.
  class BackInStockReport < Base
    KINDS = %w[completo produtos pedidos avisos receita].freeze
    STATUSES = BackInStockAlerts::STATUSES
    EVENTS = { 'delivery' => 'Entregue', 'open' => 'Aberto', 'click' => 'Clicado', 'bounce' => 'Devolvido',
               'complaint' => 'Spam' }.freeze

    def initialize(report, kind)
      super()
      @report = report
      @kind = kind.presence_in(KINDS) || 'completo'
    end

    def filename = "de_volta_ao_estoque_#{@kind}_#{stamp}.xlsx"

    def to_xlsx
      workbook = RubyXL::Workbook.new
      sheets = @kind == 'completo' ? %w[resumo produtos pedidos avisos receita] : [@kind]
      sheets.each_with_index do |name, index|
        sheet = index.zero? ? workbook[0] : workbook.add_worksheet
        title, headers, rows = send("#{name}_sheet")
        sheet.sheet_name = title
        write_row(sheet, 0, headers)
        rows.each.with_index(1) { |values, row| write_row(sheet, row, values) }
      end
      workbook.stream.string
    end

    private

    def resumo_sheet
      o = @report.overview
      t = o[:totals]
      ['Resumo', %w[Indicador Valor],
       [['Período', @report.period.label], ['Produtos pedidos', t[:variants]], ['Pedidos de aviso', t[:requests]],
        ['Avisos enviados', t[:notified]], ['Compras depois do aviso', t[:purchases]], ['Receita', t[:revenue]],
        ['Pessoas esperando agora', o[:waiting][:people]], ['Variantes esperadas agora', o[:waiting][:variants]],
        ['Valor esperando', o[:waiting][:value]]]]
    end

    def produtos_sheet
      ['Produtos', ['Produto', 'Variante', 'SKU', 'Preço', 'Esperando', 'Últimos 7 dias', 'Valor esperando', 'Idade média (dias)',
                    'Total histórico', 'Já avisados', 'Estoque', 'Esperando desde'],
       @report.all_variants.map do |v|
         [v[:product], v[:variant], v[:sku], v[:price], v[:waiting], v[:recent], v[:value], v[:avg_age_days], v[:history],
          v[:notified], v[:stock], date(v[:since])]
       end]
    end

    def pedidos_sheet
      ['Pedidos de aviso', ['Produto', 'Variante', 'SKU', 'E-mail', 'Telefone', 'Status', 'Pedido em', 'Avisado em', 'Cancelado em'],
       @report.filtered_requests.map do |a|
         [a.product_title, a.variant_title, a.sku, a.email, a.phone, STATUSES.fetch(a.status, a.status), time(a.created_at),
          time(a.notified_at), time(a.cancelled_at)]
       end]
    end

    def avisos_sheet
      ['Avisos enviados', ['Produto', 'Variante', 'E-mail', 'Pedido em', 'Avisado em', 'E-mail', 'Comprou em 7 dias'],
       @report.notification_rows.map do |a|
         [a[:product], a[:variant], a[:email], time(a[:created_at]), time(a[:notified_at]),
          a[:events].filter_map { |e| EVENTS[e] }.join(', '), a[:ordered] ? 'Sim' : 'Não']
       end]
    end

    def receita_sheet
      ['Receita', ['Pedido', 'Data', 'Valor', 'Cliente', 'Produto avisado', 'Variante', 'Avisado em'],
       @report.revenue_orders.map do |o|
         [o[:order_number], time(o[:ordered_at]), o[:total], o[:email], o[:product], o[:variant], time(o[:notified_at])]
       end]
    end

    def time(value)
      value = Time.zone.parse(value) if value.is_a?(String)
      value&.in_time_zone&.strftime('%d/%m/%Y %H:%M')
    end

    def date(value) = value && Time.zone.parse(value).strftime('%d/%m/%Y')
  end
end
