# Módulo "Favoritos" no app Shopify da Fernanda Farah.
class EnableWishlistModuleForFernandaFarah < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'favoritos')
      WHERE slug = 'fernandafarah' AND NOT ('favoritos' = ANY(shopify_app_modules))
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'favoritos') WHERE slug = 'fernandafarah'"
  end
end
