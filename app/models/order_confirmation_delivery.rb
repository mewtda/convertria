# Um envio da automação de pedido confirmado: uma mensagem para um pedido.
class OrderConfirmationDelivery < ApplicationRecord
  STATUSES = {
    'pending' => 'Agendada', 'sent' => 'Enviada', 'delivered' => 'Entregue', 'read' => 'Lida',
    'failed' => 'Falhou', 'expired' => 'Expirada', 'cancelled' => 'Cancelada'
  }.freeze
  RANK = { 'sent' => 1, 'delivered' => 2, 'read' => 3 }.freeze
  # Passou disso do horário previsto, não envia mais: um "pedido confirmado" muito atrasado só confunde.
  MAX_LATENESS = 24.hours

  # Inscrição de quem tocou em "Quero saber das novidades".
  NEWSLETTER = { 'pending' => 'Inscrição pendente', 'subscribed' => 'Inscrita nas novidades', 'already' => 'Já era inscrita',
                 'no_email' => 'Cliente sem e-mail' }.freeze

  belongs_to :client
  belongs_to :order_confirmation_message, optional: true

  validates :status, inclusion: { in: STATUSES.keys }

  before_create { self.slug ||= SecureRandom.alphanumeric(16).downcase }

  scope :pending, -> { where(status: 'pending') }
  scope :due, -> { pending.where(scheduled_at: ..Time.current) }
  scope :accepted, -> { where.not(sent_at: nil) }
  scope :search, lambda { |term|
    next if term.blank?

    like = "%#{sanitize_sql_like(term.strip)}%"
    where('order_number ILIKE :q OR first_name ILIKE :q OR email ILIKE :q OR phone ILIKE :q', q: like)
  }

  def newsletter_label = NEWSLETTER[newsletter_status]
  def pending? = status == 'pending'
  def status_label = STATUSES.fetch(status, status)
  def channel_label = OrderConfirmationMessage::CHANNELS.fetch(channel, channel)
  def contact = channel == 'email' ? email : phone
  def resendable? = %w[failed expired].include?(status) && contact.present? && order_confirmation_message_id.present?

  # Status vindo da Meta ou da SES. Pode chegar fora de ordem: só avança; falha não apaga uma leitura.
  def apply_status!(name, at: nil, error: nil)
    at ||= Time.current
    if name == 'failed'
      return if status == 'read'

      return update!(status: 'failed', error_message: error.to_s.first(250).presence || 'Não entregue')
    end
    return unless RANK.key?(name)

    attrs = {}
    attrs[:delivered_at] = delivered_at || at if RANK[name] >= 2
    attrs[:read_at] = read_at || at if name == 'read'
    attrs[:status] = name if RANK.key?(status) && RANK[name] > RANK[status]
    update!(attrs) if attrs.any?
  end
end
