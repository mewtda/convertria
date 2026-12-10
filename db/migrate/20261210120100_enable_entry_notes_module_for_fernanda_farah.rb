# Notas de Entrada também no app Shopify da Fernanda Farah.
class EnableEntryNotesModuleForFernandaFarah < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'notas_entrada')
      WHERE slug = 'fernandafarah' AND NOT ('notas_entrada' = ANY(shopify_app_modules))
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'notas_entrada') WHERE slug = 'fernandafarah'"
  end
end
