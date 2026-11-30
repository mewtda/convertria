# Chat do WhatsApp (API Oficial): uma conversa por telefone e loja, com as mensagens recebidas pelo webhook
# da Meta, as respostas da equipe, notas internas e as mensagens automáticas (carrinho, campanhas) para histórico.
class CreateWhatsappChats < ActiveRecord::Migration[7.2]
  def change
    create_table :whatsapp_chats do |t|
      t.references :client, null: false, foreign_key: true
      t.references :customer, foreign_key: { on_delete: :nullify }
      t.references :assigned_user, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :phone, null: false
      t.string :contact_name
      t.string :status, null: false, default: 'open'
      t.jsonb :tags, null: false, default: []
      t.integer :unread_count, null: false, default: 0
      t.string :last_message_preview
      t.datetime :last_message_at
      t.datetime :last_inbound_at
      t.timestamps
      t.index %i[client_id phone], unique: true
      t.index %i[client_id status last_message_at]
    end

    create_table :whatsapp_chat_messages do |t|
      t.references :whatsapp_chat, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :direction, null: false
      t.string :kind, null: false, default: 'text'
      t.text :body
      t.boolean :note, null: false, default: false
      t.string :source
      t.string :source_label
      t.string :media_id
      t.string :media_mime
      t.string :media_filename
      t.string :wamid
      t.string :reply_to_wamid
      t.string :status
      t.string :error
      t.datetime :sent_at, null: false
      t.timestamps
      t.index :wamid, unique: true
      t.index %i[whatsapp_chat_id sent_at]
    end

    create_table :whatsapp_quick_replies do |t|
      t.references :client, null: false, foreign_key: true
      t.string :shortcut, null: false
      t.text :body, null: false
      t.timestamps
      t.index %i[client_id shortcut], unique: true
    end
  end
end
