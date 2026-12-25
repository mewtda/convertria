class ShopifyEvent < ApplicationRecord
  # Desligado em 25/12/2026: ocupava quase todo o banco. Para voltar a gravar: SHOPIFY_EVENTS_ENABLED=true.
  def self.recording? = ENV['SHOPIFY_EVENTS_ENABLED'] == 'true'

  belongs_to :client
  belongs_to :integration_user

  validates :kind, presence: true
  validates :session_id, presence: true

  scope :checkout_completed, -> { where(kind: 'checkout_completed') }
  scope :added_to_cart, -> { where(kind: 'product_added_to_cart') }
  scope :product_viewed, -> { where(kind: 'product_viewed') }
  scope :page_viewed, -> { where(kind: 'page_viewed') }
end
