# Uma notificação da automação de pedido confirmado: minutos após o pagamento e o conteúdo.
# A tela só oferece WhatsApp (modelo aprovado na Meta). O envio por e-mail (assunto e texto com {nome}, {pedido}
# e {loja}) existe, mas não está na tela.
class OrderConfirmationMessage < ApplicationRecord
  CHANNELS = { 'email' => 'E-mail', 'whatsapp' => 'WhatsApp' }.freeze
  MAX_DELAY = 7.days.in_minutes.to_i
  DEFAULT_SUBJECT = 'Seu pedido {pedido} foi confirmado'.freeze
  DEFAULT_BODY = <<~TEXT.strip.freeze
    Olá, {nome},

    Obrigada por comprar na {loja}. Seu pedido {pedido} foi confirmado e já está em separação.

    Atenciosamente,
    Equipe {loja}
  TEXT

  # Texto sugerido para criar o modelo na Meta: {{1}} = nome, {{2}} = número do pedido.
  def self.suggested_template(store)
    interpolate(DEFAULT_BODY, nome: '{{1}}', pedido: '{{2}}', loja: store)
  end

  belongs_to :automation
  belongs_to :whatsapp_template, optional: true
  has_many :deliveries, class_name: 'OrderConfirmationDelivery', dependent: :nullify

  validates :channel, inclusion: { in: CHANNELS.keys }
  validates :delay_minutes, numericality: { only_integer: true, in: 0..MAX_DELAY }
  validates :subject, presence: true, length: { maximum: 200 }, if: :email?
  validates :body, presence: true, if: :email?
  validate :template_must_be_usable, if: :whatsapp?

  def email? = channel == 'email'
  def whatsapp? = channel == 'whatsapp'
  def channel_label = CHANNELS.fetch(channel, channel)
  def delay_label = delay_minutes.to_i.zero? ? 'na confirmação' : "#{delay_minutes} min depois"
  def label = "#{whatsapp_template&.label || channel_label}, #{delay_label}"

  def self.interpolate(text, values)
    text.to_s.gsub(/\{(nome|pedido|loja)\}/) { values.fetch(Regexp.last_match(1).to_sym).to_s }
  end

  private

  # Desligada, a automação salva sem modelo, para deixar tudo pronto antes da aprovação da Meta.
  def template_must_be_usable
    if whatsapp_template.nil?
      errors.add(:base, 'WhatsApp: escolha um modelo aprovado na Meta para ativar a automação') if automation&.active?
    elsif whatsapp_template.client_id != automation&.client_id
      errors.add(:base, 'WhatsApp: o modelo não pertence a esta loja')
    elsif automation.active? && !whatsapp_template.order_confirmation_ready?
      errors.add(:base, "WhatsApp: o modelo \"#{whatsapp_template.label}\" não está aprovado ou usa recursos que esta automação não preenche")
    end
  end
end
