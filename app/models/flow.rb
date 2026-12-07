# Funil (estilo Flows do Klaviyo): um gatilho e uma árvore de passos (esperar, e-mail, WhatsApp, divisões) em
# `definition` (ver Flows::Definition). Cada pessoa que dispara o gatilho vira uma FlowRun, que o Flows::Runner
# leva passo a passo. Ferramenta à parte das automações antigas (recuperação de carrinho, pedido confirmado).
class Flow < ApplicationRecord
  STATUSES = { 'draft' => 'Rascunho', 'live' => 'Ativo', 'paused' => 'Pausado' }.freeze
  TRIGGERS = { 'checkout_abandoned' => 'Abandonou o checkout', 'segment_entered' => 'Entrou no segmento' }.freeze
  DEFAULT_WAIT_MINUTES = 60

  belongs_to :client
  has_many :runs, class_name: 'FlowRun', dependent: :delete_all
  has_many :deliveries, class_name: 'FlowDelivery', dependent: :delete_all
  has_many :segment_members, class_name: 'FlowSegmentMember', dependent: :delete_all

  validates :name, presence: true, length: { maximum: 120 }
  validates :status, inclusion: { in: STATUSES.keys }
  validates :trigger_type, inclusion: { in: TRIGGERS.keys }
  validates :test_email, format: { with: URI::MailTo::EMAIL_REGEXP, message: 'não parece um e-mail válido' }, allow_blank: true
  validate :segment_from_same_client
  validate :definition_structure
  validate :trigger_locked_after_activation

  scope :live, -> { where(status: 'live') }

  attr_reader :definition_errors

  def definition=(value)
    super(Flows::Definition.sanitize(value))
  end

  def live? = status == 'live'
  def draft? = status == 'draft'
  def paused? = status == 'paused'
  def checkout_trigger? = trigger_type == 'checkout_abandoned'
  def segment_trigger? = trigger_type == 'segment_entered'
  def status_label = STATUSES.fetch(status)
  def trigger_label = TRIGGERS.fetch(trigger_type)
  def test_mode? = test_email.present? || test_phone.present?
  def segment_id = trigger_config['segment_id'].presence&.to_i
  def segment = segment_id && client.segments.find_by(id: segment_id)
  def wait_minutes = (trigger_config['wait_minutes'].presence || DEFAULT_WAIT_MINUTES).to_i
  def parsed_definition = Flows::Definition.new(definition)

  # O que impede ligar: [{ step_id:, message: }] (step_id 'trigger' = caixa do gatilho, nil = o funil todo).
  def activation_errors
    errors_list = parsed_definition.errors(client, trigger_type:, strict: true)
    errors_list.unshift(step_id: 'trigger', message: 'Escolha o segmento que dispara o funil') if segment_trigger? && segment.nil?
    errors_list
  end

  # Liga. Na primeira vez (ou religando depois de muito tempo, nunca), ninguém do passado entra: os checkouts
  # anteriores a activated_at ficam de fora e, no segmento, quem já está nele vai para a foto (salvo include_existing).
  def activate!(include_existing: false)
    @definition_errors = activation_errors
    return false if @definition_errors.any?

    transaction do
      first_time = activated_at.nil?
      update!(status: 'live', activated_at: activated_at || Time.current)
      snapshot_segment! if first_time && segment_trigger? && !include_existing
    end
    true
  end

  def pause!
    update!(status: 'paused')
  end

  def duplicate!
    client.flows.create!(name: "Cópia de #{name}".first(120), trigger_type:, trigger_config:, exit_on_purchase:,
                         definition:, status: 'draft')
  end

  def snapshot_segment!
    ids = segment.profiles.pluck(:id)
    now = Time.current
    rows = ids.map { |id| { flow_id: self.id, customer_profile_id: id, created_at: now, updated_at: now } }
    FlowSegmentMember.insert_all(rows, unique_by: %i[flow_id customer_profile_id]) if rows.any?
  end

  PRESETS = {
    'blank' => { name: 'Novo funil', trigger_type: 'checkout_abandoned', definition: {} },
    'cart' => {
      name: 'Carrinho abandonado',
      trigger_type: 'checkout_abandoned',
      definition: {
        'start' => 's1',
        'steps' => {
          's1' => { 'type' => 'whatsapp', 'whatsapp_template_id' => nil, 'next' => 's2' },
          's2' => { 'type' => 'delay', 'amount' => 1, 'unit' => 'days', 'next' => 's3' },
          's3' => { 'type' => 'email', 'email_template_id' => nil, 'next' => 's4' },
          's4' => { 'type' => 'delay', 'amount' => 2, 'unit' => 'days', 'next' => 's5' },
          's5' => { 'type' => 'split', 'condition' => { 'kind' => 'opened_email' }, 'yes' => 's6', 'no' => 's7' },
          's6' => { 'type' => 'email', 'email_template_id' => nil, 'next' => nil },
          's7' => { 'type' => 'whatsapp', 'whatsapp_template_id' => nil, 'next' => nil }
        }
      }
    },
    'welcome' => {
      name: 'Boas-vindas do segmento',
      trigger_type: 'segment_entered',
      definition: {
        'start' => 's1',
        'steps' => {
          's1' => { 'type' => 'email', 'email_template_id' => nil, 'next' => 's2' },
          's2' => { 'type' => 'delay', 'amount' => 3, 'unit' => 'days', 'next' => 's3' },
          's3' => { 'type' => 'email', 'email_template_id' => nil, 'next' => nil }
        }
      }
    },
    'winback' => {
      name: 'Reativação',
      trigger_type: 'segment_entered',
      definition: {
        'start' => 's1',
        'steps' => {
          's1' => { 'type' => 'email', 'email_template_id' => nil, 'next' => 's2' },
          's2' => { 'type' => 'delay', 'amount' => 10, 'unit' => 'days', 'next' => 's3' },
          's3' => { 'type' => 'email', 'email_template_id' => nil, 'next' => 's4' },
          's4' => { 'type' => 'delay', 'amount' => 30, 'unit' => 'days', 'next' => 's5' },
          's5' => { 'type' => 'whatsapp', 'whatsapp_template_id' => nil, 'next' => nil }
        }
      }
    }
  }.freeze

  def self.from_preset(client, key)
    preset = PRESETS.fetch(key.to_s, PRESETS['blank'])
    client.flows.create!(preset.merge(status: 'draft', definition: preset[:definition].deep_dup))
  end

  private

  def segment_from_same_client
    return if trigger_config['segment_id'].blank? || client.nil?

    errors.add(:base, 'O segmento não pertence a esta loja') unless client.segments.exists?(id: trigger_config['segment_id'])
  end

  def trigger_locked_after_activation
    return unless activated_at && will_save_change_to_trigger_type? && persisted?

    errors.add(:base, 'O gatilho não muda depois que o funil foi ligado')
  end

  # Rascunho aceita passos incompletos, mas não uma árvore quebrada. Ativo precisa estar pronto para enviar.
  def definition_structure
    return if client.nil?

    list = parsed_definition.errors(client, trigger_type:, strict: live?)
    list.each { |error| errors.add(:definition, error[:message]) }
  end
end
