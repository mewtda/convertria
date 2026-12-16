# Pedido de venda de uma filial para a outra, lido no Tiny de quem vendeu (`source_account`), e a ordem de compra que
# CustomAutomations::BranchOrder gera no Tiny de quem comprou (`tiny_account`) quando o pedido é enviado.
# `check_creating`: o Tiny não respondeu e a ordem pode ter sido criada; só continua depois que alguém confere no Tiny.
class TinyBranchOrder < ApplicationRecord
  STATUSES = {
    'waiting' => 'Aguardando o envio', 'pending' => 'Na fila', 'creating' => 'Gerando a compra',
    'check_creating' => 'Conferir no Tiny', 'created' => 'Compra gerada', 'error' => 'Erro', 'ignored' => 'Ignorado'
  }.freeze
  CREATABLE = %w[pending error].freeze
  IGNORABLE = %w[waiting pending error ignored].freeze

  belongs_to :client
  belongs_to :source_account, class_name: 'TinyAccount'
  belongs_to :tiny_account

  validates :status, inclusion: { in: STATUSES.keys }

  scope :recent, -> { order(order_date: :desc, id: :desc) }

  def status_label = STATUSES[status]
  def running? = status == 'creating'
  def needs_check? = status == 'check_creating'
  def route = "#{source_account.name} → #{tiny_account.name}"

  # Troca a situação de uma vez só: dois cliques (ou clique e rotina) não geram duas ordens.
  def claim!
    changed = self.class.where(id:, status: CREATABLE).update_all(status: 'creating', step_started_at: Time.current,
                                                                  error_message: nil, updated_at: Time.current)
    reload if changed == 1
    changed == 1
  end

  def tag_class
    return 'warning' if needs_check? || status == 'error'

    { 'created' => 'success', 'ignored' => 'neutral', 'waiting' => 'neutral' }.fetch(status, 'info')
  end
end
