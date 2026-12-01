# Provador de tamanho: produto da Shopify em cada evento e os eventos de "selecionou o tamanho" (select) e
# de compra (purchase), que vêm do atributo _size_finder do carrinho no pedido e dizem se a cliente comprou
# o tamanho recomendado (recommended_size x size).
class AddPurchaseTrackingToSizeChartEvents < ActiveRecord::Migration[7.2]
  def change
    add_column :size_chart_events, :shopify_product_id, :string
    add_column :size_chart_events, :recommended_size, :string
    add_column :size_chart_events, :quantity, :integer
    add_reference :size_chart_events, :order, foreign_key: { on_delete: :cascade }, index: false
    add_index :size_chart_events, %i[order_id shopify_product_id size], unique: true, where: 'order_id IS NOT NULL',
                                                                        name: 'index_size_chart_events_on_order_product_size'
  end
end
