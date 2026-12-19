# Cada favoritar/desfavoritar na loja (logada ou não), para o relatório de Favoritos; e o estado do envio dos
# favoritos da cliente logada para o metafield convertria.favoritos da cliente na Shopify.
class CreateWishlistEvents < ActiveRecord::Migration[7.2]
  def change
    create_table :wishlist_events do |t|
      t.references :client, null: false, foreign_key: true, index: false
      t.string :shopify_product_id, null: false
      t.string :kind, null: false
      t.string :visitor_id
      t.bigint :shopify_customer_id
      t.datetime :created_at, null: false
    end
    add_index :wishlist_events, %i[client_id created_at]
    add_index :wishlist_events, %i[client_id shopify_product_id]

    add_column :customer_wishlists, :shopify_synced_at, :datetime
    add_column :customer_wishlists, :shopify_error, :string
  end
end
