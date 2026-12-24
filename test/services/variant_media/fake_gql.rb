module VariantMedia
  # Dublê do Shopify::Client: um produto, com metafields em memória.
  class FakeGql
    attr_reader :metafields

    def initialize(product: nil, products: [], error: nil)
      @product = product
      @products = products
      @error = error
      @metafields = {}
    end

    def query(text, variables: nil)
      raise StandardError, @error if @error && text.include?('metafieldsSet')

      case text
      when /metafieldsSet/ then variables[:metafields].each { |m| @metafields[[m[:ownerId], m[:key]]] = m[:value] } && { 'metafieldsSet' => { 'userErrors' => [] } }
      when /metafieldsDelete/ then variables[:metafields].each { |m| @metafields.delete([m[:ownerId], m[:key]]) } && { 'metafieldsDelete' => { 'userErrors' => [] } }
      when /products\(/ then { 'products' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => @products } }
      when /product\(/ then { 'product' => @product }
      when /collections\(/ then { 'collections' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => [{ 'title' => 'Calças', 'handle' => 'calcas', 'productsCount' => { 'count' => 3 } }] } }
      when /shop \{ metafield/ then { 'shop' => { 'metafield' => @metafields[['shop', variables[:key]]]&.then { |v| { 'value' => v } } } }
      else { 'shop' => { 'id' => 'shop' } }
      end
    end

    # Calça com CHERRY (fotos 1 a 3) e MARROM (4 a 6), como na Patogê.
    def self.product(starts: { 'CHERRY' => 1, 'MARROM' => 4 }, media: (1..6).map { |i| ["foto #{i}", "https://cdn/f#{i}.jpg"] })
      { 'id' => 'gid://shopify/Product/10', 'title' => 'Calça', 'onlineStorePreviewUrl' => 'https://loja/p',
        'options' => [{ 'name' => 'Cor', 'optionValues' => starts.keys.map { |v| { 'name' => v } } },
                      { 'name' => 'Tamanho', 'optionValues' => [{ 'name' => '36' }, { 'name' => '38' }] }],
        'media' => { 'nodes' => media.each_with_index.map { |(alt, url), i| { 'id' => "gid://shopify/MediaImage/#{i + 1}", 'alt' => alt, 'mediaContentType' => 'IMAGE', 'preview' => { 'image' => { 'url' => url } } } } },
        'metafield' => nil,
        'variants' => { 'pageInfo' => { 'hasNextPage' => false }, 'nodes' => starts.flat_map do |color, id|
          %w[36 38].map do |size|
            { 'sku' => "850-#{color}-#{size}", 'selectedOptions' => [{ 'name' => 'Cor', 'value' => color }, { 'name' => 'Tamanho', 'value' => size }],
              'media' => { 'nodes' => id ? [{ 'id' => "gid://shopify/MediaImage/#{id}" }] : [] } }
          end
        end } }
    end

    def self.row(product, configured: false)
      product.slice('id', 'title', 'options').merge('status' => 'ACTIVE', 'mediaCount' => { 'count' => 6 }, 'featuredMedia' => nil,
                                                    'metafield' => configured ? { 'value' => '{"opcao":"Cor","valores":{"CHERRY":[1]}}' } : nil)
    end
  end
end
