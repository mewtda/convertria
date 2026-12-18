# Módulo "Mushrooms" (cupons do portal de assinaturas) no app Shopify da Mushin.
class EnableMushroomsModuleForMushin < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'mushrooms')
      WHERE lower(name) = 'mushin' AND NOT ('mushrooms' = ANY(shopify_app_modules))
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'mushrooms') WHERE lower(name) = 'mushin'"
  end
end
