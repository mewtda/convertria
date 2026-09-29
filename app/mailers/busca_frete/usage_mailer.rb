module BuscaFrete
  class UsageMailer < ApplicationMailer
    default from: -> { ENV.fetch('BUSCA_FRETE_MAIL_FROM', 'Busca Frete <nao-responda@mewtda.com.br>') }

    def quota_alert(client, level)
      @client = client
      @level = level
      subject = level >= 100 ? 'Busca Frete: sua cota de cotações acabou' : 'Busca Frete: você usou 80% da sua cota'
      mail(to: client.shop_email, subject: subject)
    end
  end
end
