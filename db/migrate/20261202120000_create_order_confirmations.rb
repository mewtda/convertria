# Automação "Notificação de pedido confirmado": as mensagens de cada loja (modelo de WhatsApp e minutos após o pagamento)
# e um envio por mensagem e pedido, que é a base do relatório.
class CreateOrderConfirmations < ActiveRecord::Migration[7.2]
  def change
    change_table :automations, bulk: true do |t|
      t.string :test_email
      t.datetime :activated_at
      t.datetime :orders_checked_at
    end

    create_table :order_confirmation_messages do |t|
      t.references :automation, null: false, foreign_key: { on_delete: :cascade }
      t.references :whatsapp_template, foreign_key: { on_delete: :nullify }
      t.string :channel, null: false, default: 'whatsapp'
      t.integer :delay_minutes, null: false, default: 0
      t.string :subject
      t.text :body
      t.timestamps
    end

    create_table :order_confirmation_deliveries do |t|
      t.references :client, null: false, foreign_key: { on_delete: :cascade }
      t.references :order_confirmation_message, foreign_key: { on_delete: :nullify },
                                                index: { name: 'idx_order_confirmation_deliveries_message' }
      t.string :channel, null: false
      t.string :shopify_order_id, null: false
      t.string :order_number, null: false
      t.string :first_name
      t.string :email
      t.string :phone
      t.decimal :total_price, precision: 12, scale: 2
      t.datetime :confirmed_at, null: false
      t.datetime :scheduled_at, null: false
      t.string :status, null: false, default: 'pending'
      t.string :error_message
      t.string :subject_sent
      t.text :body_sent
      t.string :provider_message_id
      t.datetime :sent_at
      t.datetime :delivered_at
      t.datetime :read_at
      t.timestamps
      t.index %i[order_confirmation_message_id shopify_order_id], unique: true, name: 'idx_order_confirmation_deliveries_unique'
      t.index %i[client_id confirmed_at], name: 'idx_order_confirmation_deliveries_client_date'
      t.index %i[client_id status scheduled_at], name: 'idx_order_confirmation_deliveries_due'
      t.index :provider_message_id, name: 'idx_order_confirmation_deliveries_provider'
    end

    add_reference :email_events, :order_confirmation_delivery,
                  foreign_key: { on_delete: :nullify }, index: { name: 'idx_email_events_order_confirmation' }
  end
end
