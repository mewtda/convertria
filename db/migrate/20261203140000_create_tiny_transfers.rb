# Ordens de compra atendidas no Tiny da 01 e o andamento da transferência de cada uma para a 03.
class CreateTinyTransfers < ActiveRecord::Migration[7.2]
  def change
    create_table :tiny_transfers do |t|
      t.references :client, null: false, foreign_key: true
      t.string :tiny_order_id, null: false
      t.string :order_number
      t.date :order_date, null: false
      t.string :supplier
      t.decimal :order_total, precision: 12, scale: 2
      t.string :status, null: false, default: 'pending'
      t.datetime :step_started_at
      t.jsonb :items, null: false, default: []
      t.decimal :note_total, precision: 12, scale: 2
      t.string :out_note_id
      t.string :out_note_number
      t.datetime :emitted_at
      t.string :in_note_id
      t.datetime :stock_posted_at
      t.jsonb :stock_before, null: false, default: {}
      t.jsonb :stock_after, null: false, default: {}
      t.datetime :stock_checked_at
      t.text :error_message
      t.timestamps
    end
    add_index :tiny_transfers, %i[client_id tiny_order_id], unique: true
  end
end
