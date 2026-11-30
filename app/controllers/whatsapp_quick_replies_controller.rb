# Respostas rápidas do chat ("/atalho" na caixa de texto). Criadas e apagadas pela janela de configurações do chat.
class WhatsappQuickRepliesController < ApplicationController
  include ClientScoped

  before_action -> { redirect_to(crm_path) unless current_user.admin? }
  before_action :set_client

  def create
    return redirect_to(chats_path, alert: 'Nenhum cliente selecionado.') unless @client

    reply = @client.whatsapp_quick_replies.new(params.require(:whatsapp_quick_reply).permit(:shortcut, :body))
    if reply.save
      redirect_to chats_path(id: params[:chat_id], settings: 1), notice: "Resposta rápida /#{reply.shortcut} criada."
    else
      redirect_to chats_path(id: params[:chat_id], settings: 1), alert: reply.errors.full_messages.to_sentence
    end
  end

  def destroy
    @client&.whatsapp_quick_replies&.find_by(id: params[:id])&.destroy
    redirect_to chats_path(id: params[:chat_id], settings: 1), notice: 'Resposta rápida apagada.'
  end
end
