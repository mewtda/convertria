# Um envio de um passo do funil para uma pessoa. Único por (run, passo): o mesmo passo nunca sai duas vezes.
class FlowDelivery < ApplicationRecord
  STATUSES = %w[sent failed blocked skipped].freeze
  CHANNELS = %w[email whatsapp].freeze

  belongs_to :flow_run
  belongs_to :flow
  belongs_to :client
  has_many :email_events, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }
  validates :channel, inclusion: { in: CHANNELS }
  validates :step_id, presence: true

  scope :sent, -> { where(status: 'sent') }
end
