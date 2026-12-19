module Wishlists
  # Leva os favoritos da cliente logada para o metafield convertria.favoritos (lista de produtos) da cliente na
  # Shopify: aparece na ficha da cliente no admin e serve para segmentos e Flow. Lista vazia apaga o metafield.
  # Precisa do escopo write_customers no app da loja; sem ele, o erro fica em CustomerWishlist#shopify_error.
  class PushToShopifyJob < ApplicationJob
    queue_as :default

    NAMESPACE = 'convertria'.freeze
    KEY = 'favoritos'.freeze

    SET = <<~GRAPHQL.freeze
      mutation($m: [MetafieldsSetInput!]!) { metafieldsSet(metafields: $m) { userErrors { field message } } }
    GRAPHQL
    DELETE = <<~GRAPHQL.freeze
      mutation($m: [MetafieldIdentifierInput!]!) { metafieldsDelete(metafields: $m) { userErrors { field message } } }
    GRAPHQL

    def perform(wishlist_id, shopify: nil)
      wishlist = CustomerWishlist.find_by(id: wishlist_id) or return
      shopify ||= Shopify::Client.new(wishlist.client)
      owner = "gid://shopify/Customer/#{wishlist.shopify_customer_id}"

      data = if wishlist.product_ids.any?
               value = wishlist.product_ids.map { |id| "gid://shopify/Product/#{id}" }.to_json
               shopify.query(SET, variables: { m: [{ ownerId: owner, namespace: NAMESPACE, key: KEY,
                                                     type: 'list.product_reference', value: }] })['metafieldsSet']
             else
               shopify.query(DELETE, variables: { m: [{ ownerId: owner, namespace: NAMESPACE, key: KEY }] })['metafieldsDelete']
             end
      errors = Array(data&.dig('userErrors')).map { |e| e['message'] }
      wishlist.update_columns(shopify_synced_at: (Time.current if errors.empty?), shopify_error: errors.join(', ').first(250).presence)
    rescue StandardError => e
      wishlist&.update_columns(shopify_error: e.message.first(250))
    end
  end
end
