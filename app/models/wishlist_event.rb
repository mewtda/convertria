# Um favoritar (add) ou desfavoritar (remove) na loja. visitor_id: id aleatório do navegador, para contar pessoas
# sem identificar quem não está logada; shopify_customer_id só quando a cliente está logada (id assinado pelo tema).
class WishlistEvent < ApplicationRecord
  KINDS = %w[add remove].freeze

  belongs_to :client

  validates :kind, inclusion: { in: KINDS }
  validates :shopify_product_id, format: { with: /\A\d{1,20}\z/ }
end
