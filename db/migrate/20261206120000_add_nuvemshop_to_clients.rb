# Loja Nuvemshop do cliente, conectada pelo app "Mewtda CRM" (Portal de Parceiros, app 57123).
# O token da Nuvemshop não expira: só deixa de valer quando a loja desinstala o app.
# Tolerante a colunas que já existam: uma migração anterior (20261203170000, fora do repositório)
# chegou a criar parte delas em algum banco.
class AddNuvemshopToClients < ActiveRecord::Migration[7.2]
  COLUMNS = {
    nuvemshop_store_url: :string,
    nuvemshop_store_id: :string,
    nuvemshop_access_token: :text,
    nuvemshop_connected_at: :datetime,
    nuvemshop_synced_at: :datetime
  }.freeze

  def up
    COLUMNS.each do |name, type|
      add_column :clients, name, type unless column_exists?(:clients, name)
    end
    return if index_exists?(:clients, :nuvemshop_store_id)

    add_index :clients, :nuvemshop_store_id, unique: true, where: 'nuvemshop_store_id IS NOT NULL'
  end

  def down
    remove_index :clients, :nuvemshop_store_id, if_exists: true
    COLUMNS.each_key { |name| remove_column :clients, name, if_exists: true }
  end
end
