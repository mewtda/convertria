module PreSale
  # Dublê da ShopifyApi: guarda o que seria feito na Shopify.
  class FakeApi
    attr_reader :adjustments, :denied, :metafields, :tags, :removed_tags, :webhooks

    def initialize(product)
      @product = product
      @adjustments = []
      @denied = []
      @metafields = {}
      @tags = []
      @removed_tags = []
      @webhooks = []
    end

    def product(_id) = @product
    def adjust_inventory(variant, location, delta) = (@adjustments << [variant[:id], location, delta] if delta != 0)
    def deny_overselling(_product, ids) = @denied.concat(ids)
    def write_metafields(records) = records.each { |r| @metafields[r.shopify_variant_id] = r.metafield_value }
    def add_order_tag(order_id, tag) = @tags << [order_id, tag]
    def remove_order_tag(order_id, tag) = @removed_tags << [order_id, tag]
    def ensure_order_webhooks(url) = @webhooks << url
  end
end
