# A API v3 volta só para ler as ordens de compra (a v2 não lê). Segredos criptografados.
class RestoreTinyApiV3 < ActiveRecord::Migration[7.2]
  def change
    change_table :tiny_accounts, bulk: true do |t|
      t.string :app_client_id
      t.text :app_client_secret
      t.text :access_token
      t.text :refresh_token
      t.datetime :access_token_expires_at
      t.datetime :connected_at
      t.string :connection_error
    end
  end
end
