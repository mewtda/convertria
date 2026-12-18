# Chamadas que apps de fora (ex.: o portal da Mushin) fazem à Admin API da loja passando pelo Convertria
# (Integrations::ShopifyController): usa o token e os IPs liberados do app ConvertriaCRM da loja.
class CreateShopifyProxyCalls < ActiveRecord::Migration[7.2]
  def change
    create_table :shopify_proxy_calls do |t|
      t.references :client, null: false, foreign_key: true
      t.references :integration_user, foreign_key: true
      t.string :operation, null: false
      t.string :status, null: false
      t.jsonb :summary, null: false, default: {}
      t.text :error_message
      t.integer :duration_ms
      t.timestamps
    end
    add_index :shopify_proxy_calls, %i[client_id created_at]
  end
end
