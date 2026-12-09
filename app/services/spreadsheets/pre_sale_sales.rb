module Spreadsheets
  # Pré-venda: cada item vendido, com os filtros da tela de Vendas.
  class PreSaleSales < Base
    HEADERS = ['Pedido', 'Data do pedido', 'Cliente', 'E-mail', 'Telefone', 'Produto', 'Variante', 'Quantidade',
               'Valor', 'Chega em', 'Status', 'Cancelado em', 'Atendimento', 'Justificativa', 'Decidido em'].freeze

    def initialize(report)
      super()
      @report = report
    end

    def filename = "pre_venda_vendas_#{stamp}.xlsx"

    private

    def sheet_name = 'Vendas'
    def headers = HEADERS

    def rows
      @report.items.map do |item|
        [item.order_name, item.ordered_at&.strftime('%d/%m/%Y %H:%M'), item.customer_name, item.customer_email, item.customer_phone,
         item.product_title, item.variant_title, item.quantity, item.total_price&.to_f, item.arrives_on.strftime('%d/%m/%Y'),
         PreSale::Report.status_label(item), item.cancelled_at&.strftime('%d/%m/%Y %H:%M'),
         PreSale::SetOutcome.label(item.outcome), item.outcome_note, item.outcome_at&.strftime('%d/%m/%Y %H:%M')]
      end
    end
  end
end
