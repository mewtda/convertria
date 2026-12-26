require 'test_helper'

class SizeCharts::RecommenderTest < ActiveSupport::TestCase
  def setup
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    Product.create!(client: @client, shopify_variant_id: '1', option1: 'P/36')
    Product.create!(client: @client, shopify_variant_id: '2', option1: 'P/36')
    Product.create!(client: @client, shopify_variant_id: '3', option1: 'M/38-40')
    Product.create!(client: @client, shopify_variant_id: '4', option1: 'M/38-40')
    Product.create!(client: @client, shopify_variant_id: '5', option1: 'G/42')
    Product.create!(client: @client, shopify_variant_id: '6', option1: 'G/42')
    Product.create!(client: @client, shopify_variant_id: '7', option1: 'UNICO')
    @charts = SizeCharts::DefaultTables.new(@client).call
    @dresses = @charts.find { |c| c.name.start_with?('Vestidos') }
  end

  def recommend(chart = @dresses, **inputs) = SizeCharts::Recommender.new(chart, **inputs).call

  test 'tabelas padrão usam os tamanhos da loja e a numeração brasileira' do
    assert_equal ['Vestidos, blusas e conjuntos', 'Calças, saias e shorts', 'Casacos e jaquetas'], @charts.map(&:name)
    assert_equal %w[P/36 M/38-40 G/42], @dresses.sizes
    assert_equal [88.0, 96.0], @dresses.range_for('M/38-40', 'busto')
    assert_equal %w[cintura quadril], @charts.second.measures
    assert_includes @dresses.product_types, 'Vestido'
    assert_empty SizeCharts::DefaultTables.new(@client).call, 'não duplica'
  end

  test 'recomenda pelo corpo estimado e respeita o caimento' do
    assert_equal 'P/36', recommend(height: 165, weight: 55, age: 30).size
    assert_equal 'M/38-40', recommend(height: 165, weight: 66, age: 30).size
    assert_equal 'G/42', recommend(height: 168, weight: 80, age: 40, abdomen: 4).size

    justo = recommend(height: 165, weight: 61, age: 30, fit: 1).size
    folgado = recommend(height: 165, weight: 61, age: 30, fit: 5).size
    assert_operator @dresses.sizes.index(folgado), :>=, @dresses.sizes.index(justo)
  end

  test 'medidas informadas valem mais que a estimativa, e avisa quando passa do maior tamanho' do
    result = recommend(known: { 'busto' => 99, 'cintura' => 80, 'quadril' => 106 })
    assert_equal 'G/42', result.size
    assert_equal 'ideal', result.fit['busto']

    big = recommend(height: 160, weight: 110, age: 50, abdomen: 5)
    assert_equal 'G/42', big.size
    assert_equal 'above', big.edge
  end

  test 'só considera os tamanhos que o produto vende e recusa dados inválidos' do
    assert_equal 'M/38-40', recommend(height: 165, weight: 55, only: %w[M/38-40 G/42]).size
    assert_nil recommend(height: 20, weight: 5)
  end

  test 'produto acha a tabela por id, tipo ou tag' do
    other = @client.size_charts.create!(name: 'Peça especial', measures: %w[busto], rows: [{ 'size' => 'U', 'values' => { 'busto' => [80, 100] } }],
                                        product_ids: ['999'], product_tags: ['Ampla'])
    assert_equal other, SizeChart.for_product(@client, product_id: 999, product_type: 'Vestido')
    assert_equal @dresses, SizeChart.for_product(@client, product_id: 1, product_type: 'vestido')
    assert_equal other, SizeChart.for_product(@client, product_type: 'Bolsa', tags: ['ampla'])
    assert_nil SizeChart.for_product(@client, product_type: 'Bolsa')
  end

  test 'produto masculino não usa tabela feminina do mesmo tipo, e tipo com tag ganha de só tipo' do
    row = [{ 'size' => '38', 'values' => { 'cintura' => [82, 88] } }]
    women = @client.size_charts.create!(name: 'Fem', gender: 'feminino', measures: %w[cintura], rows: row, product_types: ['Calças'])
    skinny = @client.size_charts.create!(name: 'Skinny', gender: 'feminino', measures: %w[cintura], rows: row, product_types: ['Calças'], product_tags: ['Skinny'])
    men = @client.size_charts.create!(name: 'Masc', gender: 'masculino', measures: %w[cintura], rows: row, product_types: ['Calças'])

    pick = ->(*tags) { SizeChart.for_product(@client, product_type: 'Calças', tags:) }
    assert_equal women, pick.call('Feminino', 'Reta')
    assert_equal skinny, pick.call('Feminino', 'Skinny')
    assert_equal men, pick.call('Masculino', 'Skinny')
    assert_equal women, pick.call('Feminino', 'Masculino')
    assert_nil SizeChart.for_product(@client, product_type: 'Vestido', tags: ['Masculino'])
  end
end
