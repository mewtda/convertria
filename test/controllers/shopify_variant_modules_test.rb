require 'test_helper'
require_relative '../services/variant_media/fake_gql'

# Módulos "Imagens por variação" e "Variantes na coleção" do app da loja.
class ShopifyVariantModulesTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "loja-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo', shopify_access_token: 'shpat',
                             shopify_app_modules: %w[imagens_variacao variantes_colecao])
    @slug = { client_slug: @client.slug }
    @product = VariantMedia::FakeGql.product
  end

  def bearer
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, 'segredo', 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  def with_shopify(gql = VariantMedia::FakeGql.new(product: @product, products: [VariantMedia::FakeGql.row(@product)]))
    Shopify::Client.stub(:new, gql) { yield gql }
  end

  def saved(gql) = JSON.parse(gql.metafields.fetch(['gid://shopify/Product/10', 'imagens_variacao']))

  test 'pages open only with the module on, and data needs the session token' do
    get shopify_app_path(**@slug)
    assert_select "s-app-nav s-link[href='#{shopify_app_variant_images_path(**@slug)}']", text: 'Imagens por variação'
    assert_select "s-app-nav s-link[href='#{shopify_app_collection_variants_path(**@slug)}']", text: 'Variantes na coleção'

    [shopify_app_variant_images_path(**@slug), shopify_app_collection_variants_path(**@slug)].each do |path|
      get path
      assert_response :success
    end
    [shopify_app_variant_images_products_path(**@slug), shopify_app_collection_variants_data_path(**@slug)].each do |path|
      get path
      assert_response :unauthorized
    end

    @client.update!(shopify_app_modules: [])
    get shopify_app_variant_images_path(**@slug)
    assert_redirected_to shopify_app_path(**@slug)
    get shopify_app_collection_variants_data_path(**@slug), headers: bearer
    assert_response :forbidden
  end

  test 'choosing photos saves the product metafield; no photos clears it' do
    with_shopify do |gql|
      get shopify_app_variant_images_product_path(**@slug, id: 10), headers: bearer
      assert_equal ['Cor', 6], [response.parsed_body['color_option'], response.parsed_body['media'].size]

      post shopify_app_variant_images_save_path(**@slug, id: 10), headers: bearer, as: :json, params: { option: 'Cor', values: { CHERRY: [2, 1], MARROM: [4] } }
      assert_response :success
      assert_equal({ 'opcao' => 'Cor', 'valores' => { 'CHERRY' => [2, 1], 'MARROM' => [4] } }, saved(gql))

      post shopify_app_variant_images_save_path(**@slug, id: 10), headers: bearer, as: :json, params: { option: 'Cor', values: {} }
      assert_equal false, response.parsed_body['configured']
      assert_empty gql.metafields
    end
  end

  test 'suggestion does not save; bulk saves and keeps configured products' do
    with_shopify do |gql|
      get shopify_app_variant_images_suggest_path(**@slug, id: 10, method_name: 'ordem'), headers: bearer
      assert_equal [4, 5, 6], response.parsed_body.dig('assignment', 'valores', 'MARROM')
      assert_empty gql.metafields

      post shopify_app_variant_images_bulk_path(**@slug), headers: bearer, as: :json, params: { method_name: 'ordem', ids: [10] }
      assert_equal %w[feito], response.parsed_body['results'].pluck('status')
      assert_equal [1, 2, 3], saved(gql).dig('valores', 'CHERRY')
    end

    filled = @product.merge('metafield' => { 'value' => '{"opcao":"Cor","valores":{"CHERRY":[1]}}' })
    configured = VariantMedia::FakeGql.new(product: filled, products: [VariantMedia::FakeGql.row(@product, configured: true)])
    with_shopify(configured) do |gql|
      post shopify_app_variant_images_bulk_path(**@slug), headers: bearer, as: :json, params: { method_name: 'ordem', ids: [10] }
      assert_equal %w[mantido], response.parsed_body['results'].pluck('status')
      assert_empty gql.metafields
      post shopify_app_variant_images_bulk_path(**@slug), headers: bearer, as: :json, params: { method_name: 'ordem', overwrite: true, ids: [10] }
      assert_equal %w[feito], response.parsed_body['results'].pluck('status')
      assert_equal %w[CHERRY MARROM], saved(gql)['valores'].keys

      post shopify_app_variant_images_bulk_path(**@slug), headers: bearer, as: :json, params: { clear: true, ids: [10] }
      assert_empty gql.metafields

      get shopify_app_variant_images_products_path(**@slug), headers: bearer
      assert_equal [true, ['MARROM']], response.parsed_body['products'].first.values_at('configured', 'missing'), 'cor nova ainda sem fotos'
    end
  end

  test 'bulk history keeps the latest runs, and swatch settings are saved' do
    with_shopify do |gql|
      11.times { |i| post shopify_app_variant_images_history_path(**@slug), headers: bearer, as: :json, params: { item: { method_name: 'ordem', feito: i, skipped: [{ id: 1, title: 'Calça', reason: 'x', outro: 1 }] } } }
      assert_response :success
      get shopify_app_variant_images_data_path(**@slug), headers: bearer
      items = response.parsed_body['history']
      assert_equal [10, 10, { 'id' => 1, 'title' => 'Calça', 'reason' => 'x' }], [items.size, items.first['feito'], items.first['skipped'].first]
      assert_equal false, response.parsed_body.dig('settings', 'amostras'), 'amostras começam desligadas'

      post shopify_app_variant_images_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { amostras: true, amostras_opcoes: ['Cor', 'Estampa'], cores: { Azul: '#0000ff' } } }
      assert_equal [true, %w[Cor Estampa], { 'azul' => '#0000ff' }, true], JSON.parse(gql.metafields[%w[shop imagens_variacao_config]]).values_at('amostras', 'amostras_opcoes', 'cores', 'ativo')
    end
  end

  test 'without the products permission the message says what to do' do
    with_shopify(VariantMedia::FakeGql.new(product: @product, error: 'Access denied for metafieldsSet field.')) do
      post shopify_app_variant_images_save_path(**@slug, id: 10), headers: bearer, as: :json, params: { option: 'Cor', values: { CHERRY: [1] } }
      assert_response :unprocessable_entity
      assert_match 'autorizou', response.parsed_body['error']
    end
  end

  test 'settings of both modules go to the shop metafields' do
    with_shopify do |gql|
      post shopify_app_variant_images_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { ativo: true, ocultar_sem_atribuicao: true } }
      assert_equal VariantMedia::Settings::IMAGES.merge('ocultar_sem_atribuicao' => true), JSON.parse(gql.metafields[%w[shop imagens_variacao_config]])

      get shopify_app_collection_variants_data_path(**@slug), headers: bearer
      assert_equal [true, ['Cor'], 'calcas'], [response.parsed_body.dig('settings', 'ativo'), response.parsed_body.dig('settings', 'opcoes'), response.parsed_body.dig('collections', 0, 'handle')]

      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { ativo: true, opcoes: ['Cor'], colecoes_desligadas: ['calcas'] } }
      assert_equal [true, ['calcas'], true], response.parsed_body['settings'].values_at('ativo', 'colecoes_desligadas', 'ocultar_esgotados')

      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { colecoes_desligadas: [] } }
      assert_equal [true, []], response.parsed_body['settings'].values_at('ativo', 'colecoes_desligadas'), 'religa a coleção e mantém o resto'

      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { opcoes: [' '] } }
      assert_response :unprocessable_entity
    end
  end

  test 'collection cards: each collection can have its own settings, and unknown values fall back' do
    with_shopify do |gql|
      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: {
        preco: 'faixa', titulo: 'inventado', carregar: 'rolagem', busca: true, texto_a_partir: ' Desde ', por_colecao: { calcas: { modo: 'unico', invasor: 1 } }
      } }
      assert_response :success
      stored = JSON.parse(gql.metafields[%w[shop variantes_colecao]])
      assert_equal ['faixa', 'produto_variante', 'rolagem', true, 'Desde'], stored.values_at('preco', 'titulo', 'carregar', 'busca', 'texto_a_partir')
      assert_equal VariantMedia::Settings::CARD.merge('modo' => 'unico'), stored.dig('por_colecao', 'calcas')

      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { por_colecao: {} } }
      assert_equal [{}, 'faixa'], response.parsed_body['settings'].values_at('por_colecao', 'preco'), 'a coleção volta para a geral'

      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { por_colecao: { calcas: { opcoes: [''] } } } }
      assert_response :unprocessable_entity
      post shopify_app_collection_variants_settings_path(**@slug), headers: bearer, as: :json, params: { settings: { dividir_por: 'opcao1', opcoes: [] } }
      assert_response :success
    end
  end

  test 'the collection variants page advertises Pode Trocar' do
    get shopify_app_collection_variants_path(**@slug)
    assert_select "s-button[href='https://apps.shopify.com/pode-trocar']"
  end
end
