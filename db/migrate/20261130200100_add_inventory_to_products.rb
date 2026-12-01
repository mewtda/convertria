# Estoque de cada variante (vem no sync diário de produtos) para a aba Previsão de estoque.
class AddInventoryToProducts < ActiveRecord::Migration[7.2]
  def change
    add_column :products, :inventory_quantity, :integer
    add_column :products, :inventory_tracked, :boolean, null: false, default: true
    add_column :products, :product_status, :string
    add_column :clients, :inventory_synced_at, :datetime
  end
end
