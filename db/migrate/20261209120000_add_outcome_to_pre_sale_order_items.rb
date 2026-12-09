# O que a loja fez com cada venda em pré-venda: atendida ou não atendida (com a justificativa).
class AddOutcomeToPreSaleOrderItems < ActiveRecord::Migration[7.2]
  def change
    add_column :pre_sale_order_items, :outcome, :string
    add_column :pre_sale_order_items, :outcome_note, :text
    add_column :pre_sale_order_items, :outcome_at, :datetime
  end
end
