# Mensagem de uma conversa do chat: recebida (in) ou enviada (out). Enviadas pela equipe guardam o usuário;
# automáticas (recuperação de carrinho, campanha) guardam a origem para o histórico. Nota interna não sai.
class WhatsappChatMessage < ApplicationRecord
  KINDS = %w[text image audio video document sticker template button reaction location contacts unsupported].freeze
  MEDIA_KINDS = %w[image audio video document sticker].freeze
  STATUS_RANK = { 'pending' => 0, 'sent' => 1, 'delivered' => 2, 'read' => 3, 'failed' => 4 }.freeze

  belongs_to :whatsapp_chat, inverse_of: :messages
  belongs_to :user, optional: true

  validates :direction, inclusion: { in: %w[in out] }
  validates :kind, inclusion: { in: KINDS }

  def inbound? = direction == 'in'
  def media? = MEDIA_KINDS.include?(kind) && media_id.present?

  def preview
    return "Nota: #{body}" if note?
    return body if body.present?

    { 'image' => '📷 Foto', 'audio' => '🎤 Áudio', 'video' => '🎥 Vídeo', 'document' => "📄 #{media_filename.presence || 'Documento'}",
      'sticker' => 'Figurinha', 'location' => '📍 Localização', 'contacts' => 'Contato' }.fetch(kind, 'Mensagem')
  end

  # Status que a Meta devolve pelo webhook: só avança (lida não volta para entregue); falha sempre vale.
  def apply_status!(name, error: nil)
    return unless name == 'failed' || STATUS_RANK.fetch(name, -1) > STATUS_RANK.fetch(status.to_s, -1)

    update_columns(status: name, error:, updated_at: Time.current)
  end
end
