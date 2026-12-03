# Botão "Quero saber das novidades" da mensagem de pedido confirmado: link próprio de cada envio, cliques e a
# inscrição do e-mail na Shopify.
class AddNewsletterToOrderConfirmations < ActiveRecord::Migration[7.2]
  def change
    change_table :order_confirmation_deliveries, bulk: true do |t|
      t.string :slug
      t.integer :link_clicks, null: false, default: 0
      t.datetime :clicked_at
      t.string :newsletter_status
      t.string :newsletter_error
    end
    add_index :order_confirmation_deliveries, :slug, unique: true, name: 'idx_order_confirmation_deliveries_slug'
    add_index :order_confirmation_deliveries, :newsletter_status, name: 'idx_order_confirmation_deliveries_newsletter'
  end
end
