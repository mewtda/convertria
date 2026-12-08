# Valor de cada item vendido em pré-venda (faturamento nos relatórios) e os textos da pré-venda de cada loja.
class AddTotalToPreSaleOrderItems < ActiveRecord::Migration[7.2]
  def change
    add_column :pre_sale_order_items, :total_price, :decimal, precision: 12, scale: 2
    add_column :pre_sale_order_items, :currency, :string
    # Textos da pré-venda que a loja edita no app (mensagem na página do produto e texto no pedido).
    add_column :clients, :pre_sale_settings, :jsonb, default: {}, null: false
  end
end
