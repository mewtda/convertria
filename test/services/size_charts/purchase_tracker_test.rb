require 'test_helper'

class SizeCharts::PurchaseTrackerTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja', email: "c-#{SecureRandom.hex(4)}@example.com")
    @chart = @client.size_charts.create!(name: 'Vestidos', measures: %w[busto], rows: [
      { 'size' => 'P', 'values' => { 'busto' => [84, 88] } }, { 'size' => 'M', 'values' => { 'busto' => [88, 96] } },
      { 'size' => 'G', 'values' => { 'busto' => [96, 104] } }
    ])
    @order = Order.create!(client: @client, shopify_order_id: '1', shopify_creation_date: 1.day.ago)
  end

  def track(attribute, items)
    SizeCharts::PurchaseTracker.new(client: @client, order: @order, line_items: items,
                                    note_attributes: { '_size_finder' => attribute }).call
  end

  test 'grava o tamanho comprado e o recomendado, sem duplicar quando o pedido atualiza' do
    attribute = { '111' => ['M', @chart.id, 'vestido-poa'], '222' => ['P', @chart.id, 'saia'] }.to_json
    items = [{ 'product_id' => 111, 'variant_title' => 'Preto / M', 'quantity' => 1 },
             { 'product_id' => 222, 'variant_title' => 'G / Azul', 'quantity' => 2 },
             { 'product_id' => 333, 'variant_title' => 'M', 'quantity' => 1 }]
    2.times { track(attribute, items) }

    events = @client.size_chart_events.where(kind: 'purchase').order(:shopify_product_id)
    assert_equal [%w[111 M M vestido-poa], %w[222 G P saia]], events.map { |e| [e.shopify_product_id, e.size, e.recommended_size, e.product_handle] }
    assert_equal [1, 2], events.map(&:quantity)

    report = SizeCharts::Report.new(client: @client, preset: '30')
    assert_equal 3, report.units
    assert_equal 1, report.matched_units
    assert_equal({ matched: 1, bigger: 2 }, report.accuracy.to_h)
    assert_equal 1, report.purchase_orders
  end

  test 'atributo quebrado não faz nada' do
    track('não é json', [{ 'product_id' => 111, 'variant_title' => 'M', 'quantity' => 1 }])
    assert_empty @client.size_chart_events
  end
end
