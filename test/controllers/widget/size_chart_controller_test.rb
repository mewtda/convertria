require 'test_helper'

class Widget::SizeChartControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com", site_url: 'https://loja.com.br')
    @setting = @client.create_size_chart_setting!(active: true)
    @chart = @client.size_charts.create!(name: 'Vestidos', measures: %w[busto cintura quadril], product_types: ['Vestido'], rows: [
      { 'size' => 'P/36', 'values' => { 'busto' => [84, 88], 'cintura' => [66, 70], 'quadril' => [92, 96] } },
      { 'size' => 'M/38-40', 'values' => { 'busto' => [88, 96], 'cintura' => [70, 78], 'quadril' => [96, 104] } }
    ])
  end

  test 'config devolve a tabela do tipo de produto, e nada para produto sem tabela' do
    get '/widget/size_chart/config', params: { token: @setting.public_token, product_id: '1', type: 'Vestido' }
    assert_response :success
    body = response.parsed_body
    assert body['active']
    assert_equal %w[P/36 M/38-40], body['chart']['rows'].map { |r| r['size'] }
    assert_equal '84 - 88', body['chart']['rows'].first['values']['busto']

    get '/widget/size_chart/config', params: { token: @setting.public_token, type: 'Bolsa' }
    assert_equal false, response.parsed_body['active']
  end

  test 'provador desligado ou token errado não responde' do
    @setting.update!(active: false)
    get '/widget/size_chart/config', params: { token: @setting.public_token, type: 'Vestido' }
    assert_response :not_found
  end

  test 'recomenda e registra, só do site da loja' do
    payload = { token: @setting.public_token, chart_id: @chart.id, product_handle: 'vestido-x', height: 165, weight: 56, age: 28,
                fit: 3, abdomen: 3, hip: 3, sizes: %w[P/36 M/38-40] }
    post '/widget/size_chart/recommend', params: payload, as: :json, headers: { 'Origin' => 'https://evil.example' }
    assert_response :forbidden

    post '/widget/size_chart/open', params: { token: @setting.public_token, chart_id: @chart.id }, as: :json,
                                    headers: { 'Origin' => 'https://www.loja.com.br' }
    post '/widget/size_chart/recommend', params: payload, as: :json, headers: { 'Origin' => 'https://www.loja.com.br' }
    assert_response :success
    assert_equal 'P/36', response.parsed_body['size']
    assert_equal %w[open recommend], @client.size_chart_events.order(:id).pluck(:kind)
    assert_equal 'P/36', @client.size_chart_events.last.size
  end

  test 'navegador que não manda Origin é conferido pelo Referer' do
    open_with = lambda do |headers|
      post '/widget/size_chart/open', params: { token: @setting.public_token, chart_id: @chart.id }, as: :json, headers: headers
      response.status
    end
    assert_equal 204, open_with.call('Referer' => 'https://loja.com.br/products/vestido-x?variant=1')
    assert_equal 403, open_with.call('Referer' => 'https://evil.example/loja.com.br')
    assert_equal 403, open_with.call('Referer' => 'isto não é url')
    assert_equal 403, open_with.call('Origin' => 'https://evil.example', 'Referer' => 'https://loja.com.br/')
    assert_equal 403, open_with.call('Origin' => 'null', 'Referer' => 'https://loja.com.br/')
    assert_equal 403, open_with.call({})
  end

  test 'recomendação passiva (selo com as medidas salvas) responde o tamanho sem registrar evento' do
    post '/widget/size_chart/recommend', params: { token: @setting.public_token, chart_id: @chart.id, product_handle: 'vestido-x',
                                                   height: 165, weight: 56, age: 28, fit: 3, abdomen: 3, hip: 3,
                                                   sizes: %w[P/36 M/38-40], passive: true },
                                         as: :json, headers: { 'Origin' => 'https://www.loja.com.br' }
    assert_response :success
    assert_equal 'P/36', response.parsed_body['size']
    assert_empty @client.size_chart_events
  end

  test 'selecionar o tamanho registra o produto da Shopify' do
    post '/widget/size_chart/select', params: { token: @setting.public_token, chart_id: @chart.id, product_id: '123', size: 'P/36',
                                                product_handle: 'vestido-x' }, as: :json, headers: { 'Origin' => 'https://loja.com.br' }
    assert_response :no_content
    event = @client.size_chart_events.sole
    assert_equal ['select', '123', 'P/36', 'vestido-x'], [event.kind, event.shopify_product_id, event.size, event.product_handle]
  end
end
