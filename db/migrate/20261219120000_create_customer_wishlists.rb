# Favoritos da cliente logada na loja (bandeirinha dos cards), para seguirem a conta entre aparelhos.
# wishlist_secret: chave do HMAC que o tema calcula no Liquid sobre o id da cliente ({{ customer.id | hmac_sha256 }}).
class CreateCustomerWishlists < ActiveRecord::Migration[7.2]
  def change
    add_column :clients, :wishlist_secret, :text

    create_table :customer_wishlists do |t|
      t.references :client, null: false, foreign_key: true
      t.bigint :shopify_customer_id, null: false
      t.string :product_ids, array: true, null: false, default: []
      t.timestamps
    end
    add_index :customer_wishlists, %i[client_id shopify_customer_id], unique: true
  end
end
