module BuscaFrete
  class AfterInstallJob < ApplicationJob
    queue_as :default

    SHOP_QUERY = <<~GQL.freeze
      { shop { name email plan { partnerDevelopment } } }
    GQL

    DEFINITION_MUTATION = <<~GQL.freeze
      mutation($definition: MetafieldDefinitionInput!) {
        metafieldDefinitionCreate(definition: $definition) { userErrors { code message } }
      }
    GQL

    DIMENSIONS = { 'length' => 'Comprimento (cm)', 'width' => 'Largura (cm)', 'height' => 'Altura (cm)' }.freeze

    def perform(client_id)
      client = Client.find(client_id)
      graphql = ShopifyGraphql.new(client)

      shop = graphql.query(SHOP_QUERY)['shop']
      client.update!(shop_name: shop['name'], shop_email: shop['email'],
                     dev_store: shop.dig('plan', 'partnerDevelopment') == true)

      # Definições aparecem na tela do produto; "TAKEN" em reinstalação é esperado.
      DIMENSIONS.each do |key, name|
        graphql.query(DEFINITION_MUTATION, definition: {
          name: "Busca Frete: #{name}", namespace: 'busca_frete', key: key,
          ownerType: 'PRODUCT', type: 'number_decimal', pin: true,
          description: 'Usado pelo Busca Frete para calcular o frete. Vazio = dimensão padrão da loja.'
        })
      end
    end
  end
end
