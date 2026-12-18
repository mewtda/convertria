# Uma chamada à Admin API da loja feita por um app de fora pelo Convertria (ShopifyProxy).
class ShopifyProxyCall < ApplicationRecord
  STATUSES = %w[ok error blocked].freeze
  STATUS_LABELS = { 'ok' => 'Feito', 'error' => 'Erro', 'blocked' => 'Bloqueado' }.freeze
  TAGS = { 'ok' => 'success', 'error' => 'danger', 'blocked' => 'warning' }.freeze

  belongs_to :client
  belongs_to :integration_user, optional: true

  validates :operation, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc) }
  scope :coupons, -> { where(operation: ShopifyProxy::COUPON_OPERATIONS) }

  def status_label = STATUS_LABELS.fetch(status, status)
  def tag_class = TAGS.fetch(status, 'neutral')
  def operation_label = ShopifyProxy::OPERATIONS.fetch(operation, operation)

  def as_json_for_app
    { id:, operation:, operation_label:, status:, status_label:, tone: { 'ok' => 'success', 'error' => 'critical', 'blocked' => 'warning' }[status],
      code: summary['code'], title: summary['title'], amount: summary['amount'], error: error_message, at: created_at.iso8601 }
  end
end
