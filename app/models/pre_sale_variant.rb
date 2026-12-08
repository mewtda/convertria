# Uma variante em pré-venda: quantas unidades a loja aceita vender antes de a peça existir e quando ela chega.
# A mesma configuração vai para o metafield convertria.pre_venda da variante, que o tema lê.
class PreSaleVariant < ApplicationRecord
  belongs_to :client
  has_many :order_items, class_name: 'PreSaleOrderItem', dependent: :nullify

  validates :shopify_product_id, :shopify_variant_id, :arrives_on, presence: true
  validates :quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  scope :active, -> { where(active: true) }

  def variant_gid = "gid://shopify/ProductVariant/#{shopify_variant_id}"

  def product_gid = "gid://shopify/Product/#{shopify_product_id}"

  def remaining = [quantity - sold, 0].max

  # Vale para quem compra hoje: ligada, com unidades sobrando e a data ainda não passou.
  def selling?(on: Date.current) = active? && remaining.positive? && arrives_on >= on

  # O que o tema recebe. `ativa` já desconta esgotada e data passada.
  def metafield_value
    { quantidade: quantity, vendidos: sold, data_chegada: arrives_on.iso8601, ativa: selling? }
  end

  # Atualiza a contagem pelos itens vendidos (não cancelados) e desliga quando esgota.
  def recount!
    self.sold = order_items.where(cancelled_at: nil).sum(:quantity)
    save!
  end
end
