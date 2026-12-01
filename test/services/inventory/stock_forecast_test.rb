require 'test_helper'

class Inventory::StockForecastTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja', email: "c-#{SecureRandom.hex(4)}@example.com")
    @today = Time.zone.today
  end

  def product(sku, stock:, cost: 50, status: 'active', tracked: true)
    Product.create!(client: @client, sku:, shopify_product_id: "p-#{sku}", shopify_variant_id: "v-#{sku}", shopify_product_name: "Produto #{sku}",
                    option1: 'M', cost:, inventory_quantity: stock, inventory_tracked: tracked, product_status: status)
  end

  # Vende `units` peças por semana nas `weeks` últimas semanas.
  def sell(product, units:, weeks:)
    weeks.times do |w|
      order = Order.create!(client: @client, shopify_order_id: SecureRandom.hex(6), shopify_creation_date: (w * 7 + 2).days.ago)
      OrderItem.create!(order:, product:, sku: product.sku, price: 100, quantity: units)
    end
  end

  def forecast(**opts) = Inventory::StockForecast.new(client: @client, today: @today, **opts)

  test 'ritmo estável: sugere a venda da janela + segurança − estoque' do
    hot = product('A1', stock: 10)
    sell(hot, units: 7, weeks: 20)

    variant = forecast(cover: 30, lead: 15).variants.sole
    assert_in_delta 7.0, variant.weekly, 0.01
    assert_in_delta 45.0, variant.demand, 0.2 # 1 peça/dia × 45 dias
    assert_equal 0.0, variant.safety # sem variação semanal
    assert_equal 35, variant.suggest
    assert_equal 'comprar', variant.status # 10 dias de estoque < 15 de reposição
    assert_in_delta 35 * 50, forecast(cover: 30, lead: 15).investment, 0.01
  end

  test 'ruptura, parado, excesso e o que não entra' do
    sell(product('R1', stock: 0), units: 3, weeks: 10)
    stale = product('S1', stock: 20)
    order = Order.create!(client: @client, shopify_order_id: 'old', shopify_creation_date: 200.days.ago)
    OrderItem.create!(order:, product: stale, sku: 'S1', price: 100, quantity: 1)
    sell(product('E1', stock: 500), units: 1, weeks: 12)
    product('N1', stock: 0) # nunca vendeu e sem estoque
    sell(product('X1', stock: 0, status: 'archived'), units: 5, weeks: 4)
    sell(product('U1', stock: 0, tracked: false), units: 5, weeks: 4)

    statuses = forecast.variants.to_h { |v| [v.product.sku, v.status] }
    assert_equal({ 'R1' => 'ruptura', 'S1' => 'parado', 'E1' => 'excesso' }, statuses)
    assert_equal 1, forecast.summary['ruptura']
    assert_in_delta (20 + 500) * 50, forecast.idle_value, 0.01 # parado + excesso
  end

  test 'produto novo usa a média desde a primeira venda e cresce a segurança com a variação' do
    fresh = product('F1', stock: 0)
    sell(fresh, units: 4, weeks: 3)
    variant = forecast.variants.sole
    assert_in_delta 4.0, variant.weekly, 0.01

    bumpy = product('B1', stock: 0)
    [1, 9, 1, 9, 1, 9, 1, 9, 1, 9].each_with_index do |units, w|
      order = Order.create!(client: @client, shopify_order_id: "b#{w}", shopify_creation_date: (w * 7 + 2).days.ago)
      OrderItem.create!(order:, product: bumpy, sku: 'B1', price: 100, quantity: units)
    end
    bumpy_variant = forecast.variants.find { |v| v.product.sku == 'B1' }
    assert bumpy_variant.safety.positive?
    assert bumpy_variant.suggest > bumpy_variant.demand
  end

  test 'sem 60 semanas de histórico a sazonalidade é neutra' do
    sell(product('A1', stock: 5), units: 2, weeks: 10)
    assert_equal 1.0, forecast.season
  end

  test 'sazonalidade do ano passado: a janela que vem vendeu o dobro das 12 semanas antes dela' do
    item = product('A1', stock: 0)
    # Janela de 45 dias = 7 semanas. Ano passado: semanas 52..63 (antes) venderam 2/semana; 45..51 (a janela) 4/semana.
    (52..63).each { |w| sell_at(item, w, 2) }
    (45..51).each { |w| sell_at(item, w, 4) }
    assert_equal 2.0, forecast(cover: 30, lead: 15).season
  end

  def sell_at(product, week, units)
    order = Order.create!(client: @client, shopify_order_id: SecureRandom.hex(6), shopify_creation_date: (week * 7 + 2).days.ago)
    OrderItem.create!(order:, product:, sku: product.sku, price: 100, quantity: units)
  end
end
