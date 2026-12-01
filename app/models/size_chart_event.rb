# Uso do provador na loja: open (abriu a tabela), recommend (recebeu uma recomendação de tamanho),
# select (clicou em "Selecionar tamanho") e purchase (comprou o produto depois da recomendação; size é o
# tamanho comprado e recommended_size o recomendado — vem do atributo _size_finder do pedido).
class SizeChartEvent < ApplicationRecord
  KINDS = %w[open recommend select purchase].freeze
  CART_ATTRIBUTE = '_size_finder'.freeze

  belongs_to :client
  belongs_to :size_chart, optional: true
  belongs_to :order, optional: true

  validates :kind, inclusion: { in: KINDS }
end
