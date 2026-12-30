# Pedido do site que a Shopify separou para a loja Belvedere e que caiu no Tiny da 03. CustomAutomations::StoreOrder
# passa cada um para o Tiny da 02. Os ids e horários gravados dizem até onde ele chegou: tentar de novo continua dali.
class TinyStoreOrder < ApplicationRecord
  STATUSES = {
    'waiting' => 'Aguardando pagamento', 'mixed' => 'Itens de mais de um local', 'pending' => 'Pronto para passar',
    'processing' => 'Passando para a 02', 'review' => 'Conferir a nota no Tiny da 02', 'retrying' => 'Aguardando o Tiny',
    'done' => 'Passado para a 02', 'error' => 'Erro', 'ignored' => 'Ignorado'
  }.freeze
  RUNNABLE = %w[pending review retrying error].freeze
  IGNORABLE = %w[waiting mixed pending error ignored].freeze
  # Vendidos pela Belvedere, mas ainda sem baixa no estoque da 02.
  RESERVING = %w[waiting pending processing review retrying error].freeze
  # O worker pode ter caído no meio: depois disso o pedido volta a poder andar.
  STALE_AFTER = 20.minutes
  RETRY_AFTER = 5.minutes

  belongs_to :client

  validates :status, inclusion: { in: STATUSES.keys }

  scope :recent, -> { order(order_date: :desc, id: :desc) }
  scope :stale, -> { where(status: 'processing', step_started_at: ..STALE_AFTER.ago) }
  scope :to_retry, -> { where(status: 'retrying', step_started_at: ..RETRY_AFTER.ago) }

  # SKU → quantidade vendida que o saldo da 02 ainda não mostra.
  def self.reserved_quantities(client)
    where(client:, status: RESERVING, stock_posted_at: nil).pluck(:items).flatten
                                                           .each_with_object(Hash.new(0)) { |i, sum| sum[i['sku']] += i['quantity'].to_i }
  end

  def status_label = STATUSES[status]
  def runnable? = status.in?(RUNNABLE)
  # Com pedido criado na 02, ignorar deixaria a venda nas duas contas.
  def ignorable? = status.in?(IGNORABLE) && target_order_id.nil?

  # Troca a situação de uma vez só: dois cliques (ou clique e rotina) não passam o pedido duas vezes.
  def claim!(review: self.review)
    changed = self.class.where(id:).merge(self.class.where(status: RUNNABLE).or(self.class.stale))
                  .update_all(status: 'processing', review:, step_started_at: Time.current, error_message: nil, updated_at: Time.current)
    reload if changed == 1
    changed == 1
  end

  def tag_class
    { 'done' => 'success', 'error' => 'warning', 'mixed' => 'warning', 'review' => 'warning',
      'ignored' => 'neutral', 'waiting' => 'neutral' }.fetch(status, 'info')
  end
end
