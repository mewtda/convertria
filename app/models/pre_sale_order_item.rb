# Cada item vendido em pré-venda (pedido, cliente, variante, data prevista): base da notificação às clientes.
class PreSaleOrderItem < ApplicationRecord
  belongs_to :client
  belongs_to :pre_sale_variant, optional: true

  scope :valid, -> { where(cancelled_at: nil) }
end
