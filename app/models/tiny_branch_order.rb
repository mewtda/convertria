# Histórico da automação "Venda → Compra" entre filiais, retirada em 2026-12-30. Fica só para PurchaseTransferSync
# reconhecer as ordens de compra que ela gerou e não transferi-las de volta.
class TinyBranchOrder < ApplicationRecord
  belongs_to :client
  belongs_to :source_account, class_name: 'TinyAccount'
  belongs_to :tiny_account
end
