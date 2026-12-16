# Nota de saída de uma filial para a outra (01 ↔ 03) e a entrada dela no Tiny de destino (CustomAutomations::EntryNote).
# A rotina (EntryNoteSync) acha a nota e dá entrada sozinha; o estoque só entra por clique. `check_*`: o Tiny não
# respondeu e o passo pode ter sido feito; só continua depois que alguém confere, para nada entrar duas vezes.
# `skipped`: nota entre as filiais fora da regra (outra natureza, emitida antes do início), guardada só para não ser lida de novo.
class TinyEntryNote < ApplicationRecord
  STATUSES = {
    'pending' => 'Na fila para dar entrada', 'importing' => 'Dando entrada', 'conflict' => 'Conferir produtos',
    'error' => 'Entrada não feita', 'check_importing' => 'Conferir a entrada no Tiny',
    'imported' => 'Entrada feita, falta o estoque', 'posting' => 'Lançando estoque', 'check_posting' => 'Conferir o estoque no Tiny',
    'completed' => 'Concluída', 'ignored' => 'Ignorada', 'skipped' => 'Fora da regra'
  }.freeze
  # passo => [situações em que pode começar, situação enquanto roda]
  STEPS = { 'import' => [%w[pending conflict error], 'importing'], 'post_stock' => [%w[imported], 'posting'] }.freeze
  RUNNING = STEPS.values.map(&:last).freeze
  IGNORABLE = %w[pending conflict error ignored].freeze
  # Como cada item do XML ficou no Tiny de destino.
  MATCHES = { 'found' => 'Já existia', 'missing' => 'Será criado', 'created' => 'Criado agora',
              'conflict' => 'Parecido com outro código', 'parent' => 'Mesmo código de um produto pai' }.freeze

  belongs_to :client
  belongs_to :source_account, class_name: 'TinyAccount'
  belongs_to :tiny_account

  validates :status, inclusion: { in: STATUSES.keys }
  validates :source_note_id, :access_key, presence: true

  scope :recent, -> { order(issued_at: :desc, id: :desc) }
  scope :visible, -> { where.not(status: 'skipped') }

  def status_label = STATUSES[status]
  def running? = RUNNING.include?(status)
  def needs_check? = status.start_with?('check_')
  def conflicts = items.select { |i| i['match'] == 'conflict' }
  # Itens cujo código também é de um produto pai no destino: o Tiny liga o item do XML ao pai e depois recusa o estoque.
  def parent_clashes = items.select { |i| i['match'] == 'parent' }
  def route = "#{source_account.name} → #{tiny_account.name}"

  # Troca a situação de uma vez só: dois cliques (ou clique e rotina) não começam o mesmo passo duas vezes.
  def claim!(step)
    from, to = STEPS.fetch(step)
    changed = self.class.where(id:, status: from).update_all(status: to, step_started_at: nil, error_message: nil, updated_at: Time.current)
    reload if changed == 1
    changed == 1
  end

  def tag_class
    return 'warning' if needs_check? || status.in?(%w[conflict error])

    { 'completed' => 'success', 'ignored' => 'neutral', 'skipped' => 'neutral' }.fetch(status, 'info')
  end
end
