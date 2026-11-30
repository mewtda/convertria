# Uso do provador na loja: open (abriu a tabela) e recommend (recebeu uma recomendação de tamanho).
class SizeChartEvent < ApplicationRecord
  KINDS = %w[open recommend].freeze

  belongs_to :client
  belongs_to :size_chart, optional: true

  validates :kind, inclusion: { in: KINDS }
end
