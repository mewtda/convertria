# Tabela de medidas e De volta ao estoque no app Shopify da Fernanda Farah.
class EnableSizeChartAndBackInStockModulesForFernandaFarah < ActiveRecord::Migration[7.2]
  MODULES = %w[tabela_medidas de_volta_ao_estoque].freeze

  def up
    MODULES.each do |key|
      execute <<~SQL
        UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, '#{key}')
        WHERE slug = 'fernandafarah' AND NOT ('#{key}' = ANY(shopify_app_modules))
      SQL
    end
  end

  def down
    MODULES.each do |key|
      execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, '#{key}') WHERE slug = 'fernandafarah'"
    end
  end
end
