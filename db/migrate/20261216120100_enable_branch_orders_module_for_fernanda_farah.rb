# Venda entre filiais → compra também no app Shopify da Fernanda Farah.
class EnableBranchOrdersModuleForFernandaFarah < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'pedidos_filial')
      WHERE slug = 'fernandafarah' AND NOT ('pedidos_filial' = ANY(shopify_app_modules))
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'pedidos_filial') WHERE slug = 'fernandafarah'"
  end
end
