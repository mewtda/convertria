module Spreadsheets
  # Planilha do relatório de pedido confirmado: uma linha por envio, com os filtros da tela.
  class OrderConfirmationDeliveries < Base
    def initialize(deliveries)
      super()
      @deliveries = deliveries
    end

    def filename = "pedido_confirmado_#{stamp}.xlsx"

    private

    def sheet_name = 'Pedido confirmado'

    def headers
      ['Pedido', 'Nome', 'E-mail', 'Telefone', 'Valor', 'Canal', 'Situação', 'Pagamento aprovado', 'Prevista para',
       'Enviada', 'Entregue', 'Lida ou aberta', 'Motivo', 'Cliques no botão', 'Novidades']
    end

    def rows
      @deliveries.map do |d|
        [d.order_number, d.first_name, d.email, d.phone, d.total_price&.to_f, d.channel_label, d.status_label,
         *[d.confirmed_at, d.scheduled_at, d.sent_at, d.delivered_at, d.read_at].map { |at| at&.in_time_zone&.strftime('%d/%m/%Y %H:%M') },
         d.error_message, d.link_clicks, d.newsletter_label]
      end
    end
  end
end
