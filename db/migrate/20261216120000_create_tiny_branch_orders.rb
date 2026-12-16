# Pedidos de venda de uma filial da Fernanda Farah para a outra (03 → 01 ou 01 → 03): enviado o pedido, a
# CustomAutomations::BranchOrder gera a ordem de compra com os mesmos itens na filial compradora. Temporário.
class CreateTinyBranchOrders < ActiveRecord::Migration[7.2]
  def change
    create_table :tiny_branch_orders do |t|
      t.references :client, null: false, foreign_key: true
      t.references :source_account, null: false, foreign_key: { to_table: :tiny_accounts }
      t.references :tiny_account, null: false, foreign_key: true
      t.string :sales_order_id, null: false
      t.string :sales_order_number
      t.date :order_date
      t.string :sales_status
      t.decimal :total, precision: 12, scale: 2
      t.jsonb :items, null: false, default: []
      t.string :status, null: false, default: 'waiting'
      t.datetime :step_started_at
      t.string :purchase_order_id
      t.string :purchase_order_number
      t.text :error_message
      t.timestamps
    end
    add_index :tiny_branch_orders, %i[source_account_id sales_order_id], unique: true
  end
end
