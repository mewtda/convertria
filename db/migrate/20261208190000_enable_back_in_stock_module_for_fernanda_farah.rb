# O "De volta ao estoque" vira módulo do app Shopify da loja; a Fernanda Farah já usa.
class EnableBackInStockModuleForFernandaFarah < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'de_volta_ao_estoque')
      WHERE slug = 'fernandafarah' AND NOT ('de_volta_ao_estoque' = ANY(shopify_app_modules))
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'de_volta_ao_estoque')"
  end
end
