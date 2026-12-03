# Uma ordem de compra da 01, informada na tela (a API v2 não lê ordens), e a transferência dela para a 03
# (CustomAutomations::PurchaseTransfer). `tiny_order_id` é o número da ordem: a mesma não entra duas vezes.
# Cada passo só começa por clique. `check_*`: o Tiny não respondeu e o passo pode ter sido feito; só continua depois que
# alguém confere no Tiny, para nunca sair uma segunda nota ou um segundo lançamento de estoque.
class TinyTransfer < ApplicationRecord
  STATUSES = {
    'pending' => 'Aguardando execução', 'creating' => 'Gerando nota', 'check_creating' => 'Conferir no Tiny da 01',
    'created' => 'Aguardando emissão', 'emitting' => 'Emitindo', 'emitted' => 'Emitida, falta a entrada',
    'importing' => 'Dando entrada na 03', 'check_importing' => 'Conferir no Tiny da 03',
    'imported' => 'Entrada feita, falta o estoque', 'posting' => 'Lançando estoque', 'check_posting' => 'Conferir o estoque na 03',
    'completed' => 'Concluída', 'ignored' => 'Ignorada'
  }.freeze
  # passo => [situação em que pode começar, situação enquanto roda]
  STEPS = { 'create_note' => %w[pending creating], 'emit' => %w[created emitting], 'import' => %w[emitted importing],
            'post_stock' => %w[imported posting] }.freeze
  RUNNING = STEPS.values.map(&:last).freeze

  belongs_to :client

  validates :status, inclusion: { in: STATUSES.keys }
  validates :tiny_order_id, presence: { message: 'é obrigatório' }, uniqueness: { scope: :client_id, message: 'já está na lista' }
  validates :order_date, comparison: { greater_than_or_equal_to: -> { CustomAutomations::PurchaseTransfer::START_DATE },
                                       message: 'deve ser a partir de 01/12/2026' }

  scope :recent, -> { order(order_date: :desc, id: :desc) }

  def status_label = STATUSES[status]
  def running? = RUNNING.include?(status)
  def needs_check? = status.start_with?('check_')
  def next_step = STEPS.find { |_, (from, _)| from == status }&.first

  # Troca a situação de uma vez só: dois cliques não começam o mesmo passo duas vezes.
  def claim!(step)
    from, to = STEPS.fetch(step)
    changed = self.class.where(id:, status: from).update_all(status: to, step_started_at: nil, error_message: nil, updated_at: Time.current)
    reload if changed == 1
    changed == 1
  end

  def tag_class
    return 'warning' if needs_check?

    { 'completed' => 'success', 'ignored' => 'neutral', 'pending' => 'neutral' }.fetch(status, 'info')
  end
end
