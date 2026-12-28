# Uma cotação de frete feita na loja, no checkout ou no simulador. Guarda só o CEP, sem dados da cliente.
class ShippingQuote < ApplicationRecord
  SOURCES = { 'product' => 'Produto', 'cart' => 'Carrinho', 'checkout' => 'Checkout', 'simulator' => 'Simulador' }.freeze
  OUTCOMES = { 'success' => 'Cotado', 'backup' => 'Taxa de backup', 'no_options' => 'Sem opções',
               'invalid_cep' => 'CEP inválido', 'cep_not_found' => 'CEP não existe' }.freeze
  RETENTION = 60.days

  belongs_to :client

  validates :source, inclusion: { in: SOURCES.keys }
  validates :outcome, inclusion: { in: OUTCOMES.keys }

  scope :recent, -> { order(created_at: :desc) }
end
