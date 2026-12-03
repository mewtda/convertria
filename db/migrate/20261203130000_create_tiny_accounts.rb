# Contas do Tiny/Olist de um cliente (uma por CNPJ): token da API v2 e aplicativo da API v3. Segredos criptografados.
class CreateTinyAccounts < ActiveRecord::Migration[7.2]
  def change
    create_table :tiny_accounts do |t|
      t.references :client, null: false, foreign_key: true
      t.string :name, null: false
      t.string :cnpj, null: false
      t.text :api_token
      t.string :app_client_id
      t.text :app_client_secret
      t.text :access_token
      t.text :refresh_token
      t.datetime :access_token_expires_at
      t.datetime :connected_at
      t.string :connection_error
      t.timestamps
    end
    add_index :tiny_accounts, %i[client_id cnpj], unique: true
  end
end
