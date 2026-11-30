module WhatsappChats
  # Registra no chat uma mensagem automática que saiu pela API Oficial (recuperação de carrinho, campanha),
  # para a equipe ver o histórico quando o cliente responder. Conversa nova nasce concluída: só entra na
  # caixa de entrada quando o cliente responde. Nunca atrapalha o envio: qualquer erro só vai para o log.
  module LogOutbound
    module_function

    def call(client, phone:, body:, wamid:, source:, label:)
      return if wamid.blank? || phone.blank?

      chat = client.whatsapp_chats.find_by(phone: Whatsapp::Phone.normalize(phone)) ||
             WhatsappChat.for_phone(client, phone).tap { |c| c.update_columns(status: 'closed') if c.messages.none? }
      message = chat.messages.create!(direction: 'out', kind: 'template', body:, wamid:, status: 'sent',
                                      source:, source_label: label, sent_at: Time.current)
      chat.update_columns(last_message_at: message.sent_at, last_message_preview: message.preview.to_s.first(140),
                          updated_at: Time.current)
      message
    rescue StandardError => e
      Rails.logger.warn("[WhatsappChats::LogOutbound] #{e.class}: #{e.message}")
      nil
    end
  end
end
