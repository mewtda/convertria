# Uma pessoa passando por um funil: em que passo está, quando anda de novo e por onde já passou.
class FlowRun < ApplicationRecord
  STATUSES = { 'active' => 'No funil', 'completed' => 'Concluiu', 'exited' => 'Saiu' }.freeze

  belongs_to :flow
  belongs_to :client
  belongs_to :customer_profile, optional: true
  belongs_to :abandoned_checkout, optional: true
  has_many :deliveries, class_name: 'FlowDelivery', dependent: :delete_all

  validates :status, inclusion: { in: STATUSES.keys }

  scope :active, -> { where(status: 'active') }
  scope :due, ->(now = Time.current) { active.where(next_run_at: ..now) }

  def active? = status == 'active'
  def status_label = STATUSES.fetch(status)
  def first_name = name.to_s.split.first&.capitalize.presence || 'cliente'

  def finish!(status, reason = nil)
    update!(status:, exit_reason: reason, finished_at: Time.current, next_run_at: nil)
  end
end
