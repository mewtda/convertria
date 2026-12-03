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

  # Sempre um modelo aprovado na Meta, mesmo com a automação desligada. Um modelo já salvo que a Meta pausou depois
  # não impede de salvar (para dar para desligar); ativa, a automação confere todos os modelos.
  def template_must_be_usable
    if whatsapp_template.nil?
      errors.add(:base, 'Escolha um modelo aprovado na Meta em cada notificação')
    elsif whatsapp_template.client_id != automation&.client_id
      errors.add(:base, 'O modelo não pertence a esta loja')
    elsif will_save_change_to_whatsapp_template_id? && !whatsapp_template.order_confirmation_ready?
      errors.add(:base, "O modelo \"#{whatsapp_template.label}\" não está aprovado na Meta ou usa recursos que esta automação não preenche")
    end
  end
end
