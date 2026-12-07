module StoreIntegrationsHelper
  # WhatsApp do suporte (o mesmo do rodapé), já com a mensagem de pedir a ativação.
  def support_whatsapp_url(text = 'Olá! Quero conectar a minha loja no Convertria.')
    "https://wa.me/5516992333055?text=#{ERB::Util.url_encode(text)}"
  end
end
