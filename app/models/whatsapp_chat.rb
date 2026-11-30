# Conversa do chat do WhatsApp com um telefone, numa loja. A janela de 24 horas da Meta conta da última
# mensagem do cliente: dentro dela a equipe responde com texto livre; fora, só com modelo aprovado.
class WhatsappChat < ApplicationRecord
  SERVICE_WINDOW = 24.hours
  STATUSES = %w[open closed].freeze

  belongs_to :client
  belongs_to :customer, optional: true
  belongs_to :assigned_user, class_name: 'User', optional: true
  has_many :messages, -> { order(:sent_at, :id) }, class_name: 'WhatsappChatMessage', dependent: :delete_all,
                                                   inverse_of: :whatsapp_chat

  validates :phone, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(Arel.sql('last_message_at DESC NULLS LAST'), id: :desc) }
  scope :open, -> { where(status: 'open') }
  scope :closed, -> { where(status: 'closed') }

  # Abas da caixa de entrada: minhas, da equipe (com atendente), aguardando (sem atendente) e concluídas.
  def self.for_tab(tab, user)
    case tab
    when 'mine' then open.where(assigned_user: user)
    when 'team' then open.where.not(assigned_user_id: nil)
    when 'closed' then closed
    else open.where(assigned_user_id: nil)
    end
  end

  # Acha ou cria a conversa do telefone (normalizado). Liga ao cliente da loja pelos 8 últimos dígitos.
  def self.for_phone(client, phone, name: nil)
    number = Whatsapp::Phone.normalize(phone.to_s.start_with?('+') ? phone : "+#{phone}") || phone.to_s
    chat = client.whatsapp_chats.find_or_create_by!(phone: number) { |c| c.contact_name = name.presence }
    chat.update_columns(contact_name: name) if name.present? && chat.contact_name.blank?
    chat.link_customer!
    chat
  rescue ActiveRecord::RecordNotUnique
    client.whatsapp_chats.find_by!(phone: number)
  end

  def window_open? = last_inbound_at.present? && last_inbound_at > SERVICE_WINDOW.ago
  def window_ends_at = last_inbound_at && last_inbound_at + SERVICE_WINDOW
  def display_name = customer&.name.presence || contact_name.presence || phone

  def link_customer!
    return if customer_id.present?

    tail = phone.to_s.gsub(/\D/, '').last(8)
    return if tail.length < 8

    found = Customer.where(client_id:).where("RIGHT(REGEXP_REPLACE(COALESCE(phone, ''), '\\D', '', 'g'), 8) = ? OR " \
                                             "RIGHT(REGEXP_REPLACE(COALESCE(default_address_phone, ''), '\\D', '', 'g'), 8) = ?",
                                             tail, tail).first
    update_columns(customer_id: found.id) if found
  end

  # Atualiza o resumo da conversa depois de uma mensagem nova (lista, não lidas, janela de 24h).
  def touch_with!(message)
    attrs = { last_message_at: message.sent_at, last_message_preview: message.preview.to_s.first(140), updated_at: Time.current }
    if message.inbound?
      attrs[:last_inbound_at] = message.sent_at
      attrs[:unread_count] = unread_count + 1
      attrs[:status] = 'open'
    end
    update_columns(attrs)
  end
end
