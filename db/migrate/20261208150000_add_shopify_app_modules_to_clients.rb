# Módulos que o app próprio de cada loja mostra dentro do admin da Shopify (cada cliente tem o seu app).
class AddShopifyAppModulesToClients < ActiveRecord::Migration[7.2]
  def up
    add_column :clients, :shopify_app_modules, :string, array: true, default: [], null: false
    # A Fernanda Farah já usa a Pré-venda.
    execute "UPDATE clients SET shopify_app_modules = '{pre_venda}' WHERE slug = 'fernandafarah'"
  end

  def down
    remove_column :clients, :shopify_app_modules
  end
end
