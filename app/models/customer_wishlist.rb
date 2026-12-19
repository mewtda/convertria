# Favoritos de uma cliente logada na loja Shopify (ids dos produtos, na ordem em que foram salvos).
class CustomerWishlist < ApplicationRecord
  MAX_ITEMS = 200

  belongs_to :client

  def self.clean_ids(ids)
    Array(ids).map(&:to_s).grep(/\A\d{1,20}\z/).uniq.first(MAX_ITEMS)
  end
end
