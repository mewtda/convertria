# Favoritos de uma cliente logada na loja Shopify (ids dos produtos, na ordem em que foram salvos).
# Cada mudança vai também para o metafield convertria.favoritos da cliente na Shopify (Wishlists::PushToShopifyJob).
class CustomerWishlist < ApplicationRecord
  MAX_ITEMS = 200

  belongs_to :client

  scope :with_items, -> { where.not(product_ids: []) }

  after_commit :push_to_shopify, on: %i[create update], if: -> { saved_change_to_product_ids? }

  def self.clean_ids(ids)
    Array(ids).map(&:to_s).grep(/\A\d{1,20}\z/).uniq.first(MAX_ITEMS)
  end

  def customer = client.customers.find_by(shopify_customer_id: shopify_customer_id.to_s)

  private

  def push_to_shopify
    Wishlists::PushToShopifyJob.perform_later(id) if client.shopify_configured?
  end
end
