# Notas de transferência entre as filiais da Fernanda Farah (01 ↔ 03): a saída de uma, lida no Tiny dela, e a entrada
# que CustomAutomations::EntryNote faz na outra pelo XML.
class CreateTinyEntryNotes < ActiveRecord::Migration[7.2]
  def change
    create_table :tiny_entry_notes do |t|
      t.references :client, null: false, foreign_key: true
      t.references :source_account, null: false, foreign_key: { to_table: :tiny_accounts }
      t.string :source_note_id, null: false
      t.references :tiny_account, null: false, foreign_key: true
      t.string :access_key, null: false
      t.string :number
      t.string :series
      t.string :natureza
      t.datetime :issued_at
      t.decimal :total, precision: 12, scale: 2
      t.text :xml, null: false
      t.jsonb :items, null: false, default: []
      t.string :status, null: false, default: 'pending'
      t.datetime :step_started_at
      t.string :in_note_id
      t.datetime :stock_posted_at
      t.text :error_message
      t.timestamps
    end
    add_index :tiny_entry_notes, %i[source_account_id source_note_id], unique: true
    add_index :tiny_entry_notes, %i[tiny_account_id access_key], unique: true
  end
end
