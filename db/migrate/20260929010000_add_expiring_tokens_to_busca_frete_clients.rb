class AddExpiringTokensToBuscaFreteClients < ActiveRecord::Migration[7.2]
  def change
    add_column :busca_frete_clients, :refresh_token, :text
    add_column :busca_frete_clients, :access_token_expires_at, :datetime
    add_column :busca_frete_clients, :refresh_token_expires_at, :datetime
  end
end
