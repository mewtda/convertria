require 'test_helper'
require_relative 'fake_api'

class PreSale::SaveTest < ActiveSupport::TestCase
  LOCATION = 'gid://shopify/Location/1'.freeze

  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    @api = PreSale::FakeApi.new(
      id: 10, title: 'Vestido', variants: [
        { id: 101, title: 'P', inventory_item_id: 'gid://shopify/InventoryItem/1', tracked: true, available: { LOCATION => 2 } },
        { id: 102, title: 'M', inventory_item_id: 'gid://shopify/InventoryItem/2', tracked: true, available: { LOCATION => 0 } }
      ]
    )
    @arrives = Date.current + 20
  end

  def save(items)
    PreSale::Save.call(@client, product_id: 10, location_id: LOCATION, items:, webhook_url: 'https://app.test/webhooks/shopify', api: @api)
  end

  test 'turning pre-sale on adds the units to stock, blocks overselling and writes the metafield' do
    result = save([{ variant_id: 101, quantity: 5, arrives_on: @arrives.iso8601, active: true },
                   { variant_id: 102, quantity: 0, arrives_on: '', active: false }])

    assert result.ok, result.error
    assert_equal [[101, LOCATION, 5]], @api.adjustments
    assert_equal [101], @api.denied
    assert_equal({ quantidade: 5, vendidos: 0, data_chegada: @arrives.iso8601, ativa: true }, @api.metafields[101])
    assert_equal ['https://app.test/webhooks/shopify'], @api.webhooks
    assert_equal 1, @client.pre_sale_variants.count
  end

  test 'editing adjusts stock by the difference; ending removes the unsold units' do
    save([{ variant_id: 101, quantity: 5, arrives_on: @arrives.iso8601, active: true }])
    @client.pre_sale_variants.first.update!(sold: 2)

    save([{ variant_id: 101, quantity: 8, arrives_on: @arrives.iso8601, active: true }])
    save([{ variant_id: 101, active: false }])

    assert_equal [5, 3, -6], @api.adjustments.map(&:last)
    variant = @client.pre_sale_variants.first
    assert_not variant.active?
    assert_equal 2, variant.quantity
    assert_equal false, @api.metafields[101][:ativa]
  end

  test 'invalid input changes nothing' do
    [{ quantity: 5, arrives_on: (Date.current - 1).iso8601 }, { quantity: 0, arrives_on: @arrives.iso8601 }, { quantity: 3, arrives_on: '' }].each do |attrs|
      result = save([{ variant_id: 101, active: true, **attrs }])

      assert_not result.ok
      assert result.error.present?
    end
    assert_empty @api.adjustments
    assert_equal 0, @client.pre_sale_variants.count
  end

  test 'quantity cannot go below what was already sold' do
    save([{ variant_id: 101, quantity: 5, arrives_on: @arrives.iso8601, active: true }])
    @client.pre_sale_variants.first.update!(sold: 4)

    result = save([{ variant_id: 101, quantity: 3, arrives_on: @arrives.iso8601, active: true }])

    assert_not result.ok
    assert_match 'já foram vendidas 4', result.error
  end
end
