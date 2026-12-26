class AddShopifyMissingAtToOrders < ActiveRecord::Migration[7.2]
  def change
    add_column :orders, :shopify_missing_at, :datetime
  end
end
