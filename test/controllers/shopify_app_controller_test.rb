require 'test_helper'
require_relative '../services/pre_sale/fake_api'

# Tela da Pré-venda dentro do admin da Shopify (app próprio da loja) e os webhooks de pedido desse app.
class ShopifyAppControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "loja-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo', shopify_access_token: 'shpat',
                             shopify_app_modules: %w[pre_venda])
  end

  def app_path(**params) = shopify_app_path(client_slug: @client.slug, **params)

  def bearer(secret: 'segredo')
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, secret, 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  test 'each client has its own app page, with the store app key and no data' do
    get app_path(shop: @client.shopify_shop_url, embedded: 1)

    assert_response :success
    assert_select "meta[name='shopify-api-key'][content='#{@client.shopify_api_key}']"
    assert_select "s-app-nav s-link[href='/shopify/apps/#{@client.slug}/pre-venda']", text: 'Pré-venda'
    assert_match 'Conhecer a Convertria', response.body
    assert_match "frame-ancestors https://#{@client.shopify_shop_url} https://admin.shopify.com", response.headers['Content-Security-Policy']
    assert_nil response.headers['X-Frame-Options']

    get shopify_app_path(client_slug: 'nao-existe')
    assert_response :not_found
  end

  test 'the page shows only the modules turned on for the client' do
    @client.update!(shopify_app_modules: [])
    get app_path

    assert_response :success
    assert_match 'Nenhum módulo está ativo', response.body
    assert_select "s-app-nav s-link[href*='pre-venda']", count: 0
    get shopify_app_pre_sale_state_path(client_slug: @client.slug), headers: bearer
    assert_response :forbidden
  end

  test 'the old app URL sends to the client app URL' do
    get '/shopify/app', params: { shop: @client.shopify_shop_url, embedded: 1 }

    assert_redirected_to app_path(shop: @client.shopify_shop_url, embedded: 1)
  end

  test 'data needs a valid session token from this client app' do
    get shopify_app_pre_sale_state_path(client_slug: @client.slug)
    assert_response :unauthorized

    get shopify_app_pre_sale_state_path(client_slug: @client.slug), headers: bearer(secret: 'outro')
    assert_response :unauthorized

    other = Client.create!(name: 'Outra', email: "outra-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "outra-#{SecureRandom.hex(3)}.myshopify.com",
                           shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'x', shopify_access_token: 'y', shopify_app_modules: %w[pre_venda])
    get shopify_app_pre_sale_state_path(client_slug: other.slug), headers: bearer
    assert_response :unauthorized
  end

  test 'saving a product returns the pre-sale list' do
    fake = PreSale::FakeApi.new(id: 10, title: 'Vestido', variants: [{ id: 101, title: 'P', inventory_item_id: 'i1', tracked: true, available: {} }])
    PreSale::ShopifyApi.stub(:new, fake) do
      post shopify_app_pre_sale_save_path(client_slug: @client.slug, id: 10), headers: bearer, as: :json,
                                      params: { location_id: 'gid://shopify/Location/1', items: [{ variant_id: 101, quantity: 4, arrives_on: (Date.current + 5).iso8601, active: true }] }
    end

    assert_response :success
    assert_equal 'Vestido', response.parsed_body.dig('products', 0, 'title')
    assert_equal [[101, 'gid://shopify/Location/1', 4]], fake.adjustments
    assert_equal [shopify_webhooks_url], fake.webhooks
  end

  def item(**attrs)
    @client.pre_sale_order_items.create!({ shopify_order_id: 900, shopify_line_item_id: SecureRandom.random_number(10**9), order_name: '#1001',
                                           customer_name: 'Ana', customer_email: 'ana@example.com', shopify_variant_id: 101, product_title: 'Vestido',
                                           variant_title: 'P', quantity: 2, total_price: 300, currency: 'BRL', arrives_on: Date.current + 8,
                                           ordered_at: Time.current }.merge(attrs))
  end

  test 'the Pré-venda pages open with tabs and the Convertria banner' do
    %i[shopify_app_pre_sale_path shopify_app_pre_sale_sales_path shopify_app_pre_sale_reports_path shopify_app_pre_sale_settings_path].each do |helper|
      get send(helper, client_slug: @client.slug)

      assert_response :success
      assert_select "s-button[href='#{shopify_app_pre_sale_reports_path(client_slug: @client.slug)}']", text: 'Relatórios'
      assert_match 'Conhecer a Convertria', response.body
    end
  end

  test 'sales and report data follow the filters' do
    @client.pre_sale_variants.create!(shopify_product_id: 10, shopify_variant_id: 101, product_title: 'Vestido', variant_title: 'P',
                                      quantity: 5, sold: 2, arrives_on: Date.current + 8)
    item
    item(shopify_order_id: 901, quantity: 1, cancelled_at: Time.current)

    get shopify_app_pre_sale_sales_data_path(client_slug: @client.slug), headers: bearer
    body = response.parsed_body
    assert_equal [1, 2, 300.0, 1], [body['items'].size, body.dig('summary', 'unidades'), body.dig('summary', 'faturamento'), body.dig('summary', 'canceladas')]

    get shopify_app_pre_sale_sales_data_path(client_slug: @client.slug, status: 'todos'), headers: bearer
    assert_equal 2, response.parsed_body['items'].size

    get shopify_app_pre_sale_report_data_path(client_slug: @client.slug), headers: bearer
    body = response.parsed_body
    assert_equal [2, 3, 'Ativa'], body['by_variant'].first.values_at('vendidas_periodo', 'restantes', 'status')
    assert_equal [{ 'chega_em' => (Date.current + 8).iso8601, 'unidades' => 2, 'pedidos' => 1, 'clientes' => 1 }], body['by_arrival']
  end

  test 'a pre-sale order is marked as served or not served, with the tag on the Shopify order' do
    item
    item(shopify_order_id: 901, order_name: '#1002')
    fake = PreSale::FakeApi.new({})

    PreSale::ShopifyApi.stub(:new, fake) do
      post shopify_app_pre_sale_set_outcome_path(client_slug: @client.slug, order_id: 900), headers: bearer, as: :json, params: { atendimento: 'atendido' }
      assert_response :success

      post shopify_app_pre_sale_set_outcome_path(client_slug: @client.slug, order_id: 901), headers: bearer, as: :json, params: { atendimento: 'nao_atendido' }
      assert_response :unprocessable_entity
      assert_match 'por que', response.parsed_body['error']

      post shopify_app_pre_sale_set_outcome_path(client_slug: @client.slug, order_id: 901), headers: bearer, as: :json,
                                                params: { atendimento: 'nao_atendido', justificativa: 'Fornecedor não entregou' }
      assert_response :success
    end

    assert_equal [[900, 'pré-venda atendida'], [901, 'pré-venda não atendida']], fake.tags
    assert_includes fake.removed_tags, [900, 'pré-venda não atendida']

    get shopify_app_pre_sale_sales_data_path(client_slug: @client.slug, atendimento: 'nao_atendidos'), headers: bearer
    body = response.parsed_body
    assert_equal [['#1002', 'nao_atendido', 'Fornecedor não entregou']], body['items'].map { |i| i.values_at('order_name', 'outcome', 'outcome_note') }
    assert_equal({ 'pendentes' => 0, 'atendidos' => 1, 'nao_atendidos' => 1 }, body.dig('summary', 'atendimento'))

    post shopify_app_pre_sale_set_outcome_path(client_slug: @client.slug, order_id: 12_345), headers: bearer, as: :json, params: { atendimento: 'atendido' }
    assert_response :unprocessable_entity
  end

  test 'spreadsheets download by a signed link of the same client' do
    item
    get shopify_app_pre_sale_export_link_path(client_slug: @client.slug, tipo: 'vendas'), headers: bearer
    url = response.parsed_body['url']

    get url
    assert_response :success
    assert_equal Spreadsheets::Base::CONTENT_TYPE, response.media_type
    assert_match 'pre_venda_vendas_', response.headers['Content-Disposition']

    get shopify_app_pre_sale_export_link_path(client_slug: @client.slug, tipo: 'relatorio'), headers: bearer
    get response.parsed_body['url']
    assert_response :success

    get shopify_app_pre_sale_download_path(client_slug: @client.slug, token: 'falso')
    assert_response :gone
  end

  test 'texts are saved in Convertria and in the shop metafield' do
    fake = PreSale::FakeApi.new({})
    def fake.write_shop_texts(texts) = (@shop_texts = texts)
    def fake.shop_texts = @shop_texts

    get shopify_app_pre_sale_settings_data_path(client_slug: @client.slug), headers: bearer
    assert_equal 'Pré Venda: Envio em {dias}', response.parsed_body.dig('texts', 'mensagem')

    PreSale::ShopifyApi.stub(:new, fake) do
      post shopify_app_pre_sale_save_settings_path(client_slug: @client.slug), headers: bearer, as: :json,
                                                    params: { texts: { mensagem: 'Pré Venda: envio em {dias}!', mensagem_hoje: '', propriedade: 'Envio {data}' } }
    end
    assert_response :success
    assert_equal({ 'mensagem' => 'Pré Venda: envio em {dias}!', 'mensagem_hoje' => 'Pré Venda: Envio hoje', 'propriedade' => 'Envio {data}' }, fake.shop_texts)

    post shopify_app_pre_sale_save_settings_path(client_slug: @client.slug), headers: bearer, as: :json, params: { texts: { mensagem: 'sem dias' } }
    assert_response :unprocessable_entity
  end

  test 'back in stock module: report tabs, data, pause/activate and spreadsheets' do
    get shopify_app_back_in_stock_path(client_slug: @client.slug)
    assert_redirected_to shopify_app_path(client_slug: @client.slug), 'módulo desligado'

    @client.update!(shopify_app_modules: %w[pre_venda de_volta_ao_estoque])
    get shopify_app_path(client_slug: @client.slug)
    assert_select "s-app-nav s-link[href='/shopify/apps/#{@client.slug}/de-volta-ao-estoque']", text: 'De volta ao estoque'

    %w[/ /produtos /pedidos /avisos /receita].each do |tab|
      get "/shopify/apps/#{@client.slug}/de-volta-ao-estoque#{tab.delete_suffix('/')}"
      assert_response :success
      assert_select ".cv-hero a[href$='/crm/de-volta-ao-estoque#configuracoes']", minimum: 1
      assert_select '.cv-nav a[aria-current=page]', 1
    end

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'painel'), headers: bearer
    assert_nil response.parsed_body['setting']

    post shopify_app_back_in_stock_toggle_path(client_slug: @client.slug), headers: bearer, as: :json, params: { active: true }
    assert_equal true, response.parsed_body['active']
    BackInStockAlert.create!(client: @client, shopify_product_id: 1, shopify_variant_id: 2, product_handle: 'p', product_title: 'Vestido',
                             variant_title: 'P', email: 'ana@example.com', price: 100, consented_at: Time.current)
    notified = BackInStockAlert.create!(client: @client, shopify_product_id: 1, shopify_variant_id: 3, product_handle: 'p',
                                        product_title: 'Vestido', variant_title: 'M', email: 'bia@example.com', price: 100,
                                        consented_at: Time.current)
    notified.update_columns(status: 'notified', notified_at: Time.current)

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'painel'), headers: bearer
    assert_response :success, response.body.first(3000)
    body = response.parsed_body
    assert_equal [true, 1, 2, 'Vestido'], [body.dig('setting', 'active'), body.dig('waiting', 'people'), body.dig('totals', 'requests'), body.dig('top', 0, 'product')]

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'produtos'), headers: bearer
    assert_equal [1, 5], [response.parsed_body['rows'].size, response.parsed_body['age_buckets'].size]

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'pedidos', status: 'notified'), headers: bearer
    assert_equal ['bia@example.com'], response.parsed_body['rows'].pluck('email')
    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'pedidos', q: 'ana'), headers: bearer
    assert_equal ['ana@example.com'], response.parsed_body['rows'].pluck('email')

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'avisos'), headers: bearer
    assert_equal [1, 1], [response.parsed_body.dig('rates', 'sent'), response.parsed_body['rows'].size]

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'receita'), headers: bearer
    assert_equal 0, response.parsed_body.dig('totals', 'purchases')

    get shopify_app_back_in_stock_data_path(client_slug: @client.slug, report: 'x'), headers: bearer
    assert_response :not_found

    post shopify_app_back_in_stock_toggle_path(client_slug: @client.slug), headers: bearer, as: :json, params: { active: false }
    assert_not @client.back_in_stock_setting.reload.active?

    %w[completo produtos pedidos avisos receita].each do |kind|
      get shopify_app_back_in_stock_export_link_path(client_slug: @client.slug, report: kind, periodo: '30d'), headers: bearer
      get response.parsed_body['url']
      assert_response :success
      assert_equal Spreadsheets::Base::CONTENT_TYPE, response.media_type
      assert_includes response.headers['Content-Disposition'], "de_volta_ao_estoque_#{kind}_"
    end
  end

  test 'size chart module: tabs, data, tables and pause/activate' do
    get shopify_app_size_charts_path(client_slug: @client.slug)
    assert_redirected_to shopify_app_path(client_slug: @client.slug), 'módulo desligado'

    @client.update!(shopify_app_modules: %w[pre_venda tabela_medidas])
    get shopify_app_path(client_slug: @client.slug)
    assert_select "s-app-nav s-link[href='/shopify/apps/#{@client.slug}/tabela-de-medidas']", text: 'Tabela de medidas'
    assert_select "a.cv-module[href='/shopify/apps/#{@client.slug}/tabela-de-medidas'] h3", text: /Tabela de medidas/

    [shopify_app_size_charts_path(client_slug: @client.slug), shopify_app_size_charts_tables_path(client_slug: @client.slug)].each do |path|
      get path
      assert_response :success
      assert_select ".cv-hero a[href*='/crm/tabelas-de-medidas']", minimum: 1
    end

    get shopify_app_size_charts_data_path(client_slug: @client.slug, report: 'painel')
    assert_response :unauthorized

    get shopify_app_size_charts_data_path(client_slug: @client.slug, report: 'painel'), headers: bearer
    assert_response :success
    assert_nil response.parsed_body['setting']

    post shopify_app_size_charts_toggle_path(client_slug: @client.slug), headers: bearer, as: :json, params: { active: true }
    assert_equal true, response.parsed_body['active']
    assert @client.reload.size_chart_setting.active?

    chart = @client.size_charts.create!(name: 'Vestidos', measures: %w[busto cintura], product_types: ['Vestido'], rows: [
      { 'size' => 'P/36', 'values' => { 'busto' => [84, 88], 'cintura' => [66, 70] } },
      { 'size' => 'M/38-40', 'values' => { 'busto' => [88, 96], 'cintura' => [70, 78] } }
    ])
    @client.size_chart_events.create!(kind: 'open', size_chart: chart, product_handle: 'vestido-x', shopify_product_id: '9', created_at: Time.current)
    @client.size_chart_events.create!(kind: 'recommend', size_chart: chart, product_handle: 'vestido-x', shopify_product_id: '9', size: 'P/36',
                                      created_at: Time.current, inputs: { height: 165, weight: 56 })

    get shopify_app_size_charts_data_path(client_slug: @client.slug, report: 'painel', periodo: '30'), headers: bearer
    body = response.parsed_body
    assert_equal [true, 1, 1, '30'], [body.dig('setting', 'active'), body.dig('totals', 'opens'), body.dig('totals', 'recommendations'), body.dig('period', 'key')]
    assert_equal 'P/36', body.dig('products', 0, 'top_size')

    get shopify_app_size_charts_data_path(client_slug: @client.slug, report: 'tabelas'), headers: bearer
    table = response.parsed_body['charts'].sole
    assert_equal ['Vestidos', %w[P/36 M/38-40], '84 - 88', 1, 1], [table['name'], table['rows'].pluck('size'), table.dig('rows', 0, 'values', 'busto'),
                                                                   table['opens'], table['recommendations']]

    get shopify_app_size_charts_data_path(client_slug: @client.slug, report: 'x'), headers: bearer
    assert_response :not_found

    post shopify_app_size_charts_toggle_path(client_slug: @client.slug), headers: bearer, as: :json, params: { active: false }
    assert_not @client.size_chart_setting.reload.active?
  end

  test 'wishlist module: tabs and data for panel, products and customers' do
    get shopify_app_wishlists_path(client_slug: @client.slug)
    assert_redirected_to shopify_app_path(client_slug: @client.slug), 'módulo desligado'

    @client.update!(shopify_app_modules: %w[pre_venda favoritos])
    get shopify_app_path(client_slug: @client.slug)
    assert_select "s-app-nav s-link[href='/shopify/apps/#{@client.slug}/favoritos']", text: 'Favoritos'
    assert_select "a.cv-module[href='/shopify/apps/#{@client.slug}/favoritos'] h3", text: /Favoritos/

    [shopify_app_wishlists_path(client_slug: @client.slug), shopify_app_wishlists_products_path(client_slug: @client.slug),
     shopify_app_wishlists_customers_path(client_slug: @client.slug)].each do |path|
      get path
      assert_response :success
    end

    get shopify_app_wishlists_data_path(client_slug: @client.slug, report: 'painel')
    assert_response :unauthorized

    Product.create!(client: @client, shopify_product_id: '111', shopify_variant_id: 'v1', shopify_product_name: 'Moletom Azul', sku: 'MA')
    @client.customers.create!(shopify_customer_id: '42', name: 'Ana Souza', email: 'ana@example.com')
    @client.wishlist_events.create!(kind: 'add', shopify_product_id: '111', visitor_id: 'v-1', created_at: Time.current)
    @client.customer_wishlists.create!(shopify_customer_id: 42, product_ids: %w[111])

    get shopify_app_wishlists_data_path(client_slug: @client.slug, report: 'painel', periodo: '30'), headers: bearer
    body = response.parsed_body
    assert_equal [1, 1, 1, '30'], [body.dig('totals', 'adds'), body.dig('totals', 'visitors'), body.dig('totals', 'customers'), body.dig('period', 'key')]
    assert_equal ['Moletom Azul', 1, 1], [body.dig('products', 0, 'name'), body.dig('products', 0, 'adds'), body.dig('products', 0, 'saved')]

    get shopify_app_wishlists_data_path(client_slug: @client.slug, report: 'produtos'), headers: bearer
    assert_equal 'Moletom Azul', response.parsed_body.dig('products', 0, 'name')

    get shopify_app_wishlists_data_path(client_slug: @client.slug, report: 'clientes', so: 'nao_comprou'), headers: bearer
    customer = response.parsed_body['customers'].sole
    assert_equal ['Ana Souza', ['Moletom Azul'], 0, '42'], [customer['name'], customer['products'], customer['bought'], customer['shopify_id']]

    get shopify_app_wishlists_data_path(client_slug: @client.slug, report: 'x'), headers: bearer
    assert_response :not_found
  end

  test 'order webhooks are accepted only with the store app signature' do
    body = { id: 1, line_items: [] }.to_json
    headers = { 'X-Shopify-Shop-Domain' => @client.shopify_shop_url, 'X-Shopify-Topic' => 'orders/create', 'Content-Type' => 'application/json' }
    hmac = Base64.strict_encode64(OpenSSL::HMAC.digest('sha256', 'segredo', body))

    post shopify_webhooks_path, params: body, headers: headers.merge('X-Shopify-Hmac-Sha256' => 'errado')
    assert_response :unauthorized

    assert_enqueued_with(job: PreSale::OrderWebhookJob, args: [@client.id, body]) do
      post shopify_webhooks_path, params: body, headers: headers.merge('X-Shopify-Hmac-Sha256' => hmac)
    end
    assert_response :ok
  end
end
