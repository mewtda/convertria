# A "Venda entre filiais" saiu do app Shopify. A tabela tiny_branch_orders fica, com o histórico das compras geradas.
class RemoveBranchOrdersModule < ActiveRecord::Migration[7.2]
  def up
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'pedidos_filial') " \
            "WHERE 'pedidos_filial' = ANY(shopify_app_modules)"
  end

  def down; end
end
