module OrderConfirmations
  # Assunto, HTML e texto do e-mail de pedido confirmado, com {nome}, {pedido} e {loja} preenchidos.
  class Email
    def initialize(client, message, first_name:, order_number:)
      @client = client
      @message = message
      @values = { nome: first_name.presence || 'cliente', pedido: order_number, loja: client.name }
    end

    def subject = OrderConfirmationMessage.interpolate(@message.subject, @values).squish
    def text = OrderConfirmationMessage.interpolate(@message.body, @values)

    def html
      ApplicationController.render(partial: 'order_confirmations/email', locals: { store: @client.name, logo_url:, text: })
    end

    private

    def logo_url
      return unless @client.logo.attached?

      Rails.application.routes.url_helpers.rails_blob_url(@client.logo, host: BackInStockSetting::WIDGET_HOST)
    end
  end
end
