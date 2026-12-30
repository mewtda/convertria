# Pedidos do site separados para a loja Belvedere (Fernanda Farah), passados do Tiny da 03 para o da 02
# (CustomAutomations::StoreOrder).
class CreateTinyStoreOrders < ActiveRecord::Migration[7.2]
  def change
    create_table :tiny_store_orders do |t|
      t.references :client, null: false, foreign_key: true
      t.string :source_order_id, null: false
      t.string :source_order_number
      t.string :shopify_order_id, null: false
      t.string :shopify_order_name
      t.date :order_date
      t.string :customer_name
      t.decimal :total, precision: 12, scale: 2
      t.jsonb :items, null: false, default: []
      t.string :status, null: false, default: 'waiting'
      t.boolean :review, null: false, default: false
      t.integer :attempts, null: false, default: 0
      t.datetime :step_started_at
      t.string :target_order_id
      t.string :target_order_number
      t.string :note_id
      t.string :note_number
      t.string :access_key
      t.datetime :source_cancelled_at
      t.datetime :stock_posted_at
      t.text :error_message
      t.timestamps
    end
    # Um registro por venda: se a 03 importar o pedido de novo, ele não passa duas vezes.
    add_index :tiny_store_orders, %i[client_id shopify_order_id], unique: true
  end
end
