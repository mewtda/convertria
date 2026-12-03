# O fluxo usa só a API v2, que não lê ordens de compra: as linhas da ordem são informadas na tela. As colunas da API v3
# (chaves e tokens do aplicativo) saem.
class TinyTransfersByApiV2 < ActiveRecord::Migration[7.2]
  def change
    add_column :tiny_transfers, :lines, :jsonb, null: false, default: []
    change_table :tiny_accounts, bulk: true do |t|
      t.remove :app_client_id, type: :string
      t.remove :app_client_secret, type: :text
      t.remove :access_token, type: :text
      t.remove :refresh_token, type: :text
      t.remove :access_token_expires_at, type: :datetime
      t.remove :connected_at, type: :datetime
      t.remove :connection_error, type: :string
    end
  end
end
