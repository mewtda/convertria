# Pré-venda (app Shopify embutido): a configuração de cada variante e cada item vendido em pré-venda.
class CreatePreSales < ActiveRecord::Migration[7.2]
  def change
    create_table :pre_sale_variants do |t|
      t.references :client, null: false, foreign_key: true
      t.bigint :shopify_product_id, null: false
      t.bigint :shopify_variant_id, null: false
      t.string :product_title
      t.string :variant_title
      t.string :shopify_location_id
      t.integer :quantity, null: false, default: 0
      t.integer :sold, null: false, default: 0
      t.date :arrives_on, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :pre_sale_variants, %i[client_id shopify_variant_id], unique: true

    create_table :pre_sale_order_items do |t|
      t.references :client, null: false, foreign_key: true
      t.references :pre_sale_variant, foreign_key: true
      t.bigint :shopify_order_id, null: false
      t.bigint :shopify_line_item_id, null: false
      t.string :order_name
      t.bigint :shopify_customer_id
      t.string :customer_name
      t.string :customer_email
      t.string :customer_phone
      t.bigint :shopify_variant_id, null: false
      t.string :product_title
      t.string :variant_title
      t.integer :quantity, null: false, default: 1
      t.date :arrives_on, null: false
      t.datetime :ordered_at
      t.datetime :cancelled_at
      t.datetime :notified_at
      t.timestamps
    end
    add_index :pre_sale_order_items, %i[client_id shopify_line_item_id], unique: true, name: "idx_pre_sale_items_line_item"
    add_index :pre_sale_order_items, %i[client_id shopify_order_id], name: "idx_pre_sale_items_order"
  end
end
