module WhatsappChats
  # Marca na Meta a última mensagem recebida como lida (o cliente vê os tiques azuis) quando a equipe abre a conversa.
  class MarkReadJob < ApplicationJob
    queue_as :default

    def perform(chat_id)
      chat = WhatsappChat.find_by(id: chat_id)
      wamid = chat&.messages&.where(direction: 'in')&.where&.not(wamid: nil)&.reorder(sent_at: :desc)&.pick(:wamid)
      return unless wamid

      Whatsapp::Cloud::Api.new(chat.client).mark_read(wamid)
    rescue Whatsapp::Cloud::Api::Error => e
      Rails.logger.warn("[WhatsappChats::MarkRead] conversa #{chat_id}: #{e.message}")
    end
  end
end
