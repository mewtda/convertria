module Spreadsheets
  # Pré-venda: relatório com três abas (resumo, por variante e por data de chegada).
  class PreSaleReport < Base
    def initialize(report)
      super()
      @report = report
    end

    def filename = "pre_venda_relatorio_#{stamp}.xlsx"

    def to_xlsx
      workbook = RubyXL::Workbook.new
      fill(workbook[0], 'Resumo', %w[Indicador Valor], summary_rows)
      fill(workbook.add_worksheet('Por variante'), nil,
           ['Produto', 'Variante', 'Quantidade', 'Vendidas (total)', 'Restantes', '% vendido', 'Vendidas no período',
            'Faturamento no período', 'Chega em', 'Status'],
           @report.by_variant.map do |v|
             [v[:produto], v[:variante], v[:quantidade], v[:vendidas_total], v[:restantes], v[:percentual], v[:vendidas_periodo],
              v[:faturamento], br(v[:chega_em]), v[:status]]
           end)
      fill(workbook.add_worksheet('Por data de chegada'), nil, ['Chega em', 'Unidades', 'Pedidos', 'Clientes'],
           @report.by_arrival.map { |a| [br(a[:chega_em]), a[:unidades], a[:pedidos], a[:clientes]] })
      workbook.stream.string
    end

    private

    def summary_rows
      s = @report.summary
      f = @report.filters
      [['Período', [f[:de], f[:ate]].map { |d| d&.strftime('%d/%m/%Y') || '…' }.join(' a ')],
       ['Unidades vendidas', s[:unidades]], ['Pedidos', s[:pedidos]], ['Clientes', s[:clientes]],
       ['Faturamento', s[:faturamento]], ['Unidades canceladas', s[:canceladas]]]
    end

    def fill(sheet, name, headers, rows)
      sheet.sheet_name = name if name
      write_row(sheet, 0, headers)
      rows.each.with_index(1) { |values, index| write_row(sheet, index, values) }
    end

    def br(iso) = Date.iso8601(iso).strftime('%d/%m/%Y')
  end
end
