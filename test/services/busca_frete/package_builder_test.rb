require_relative '../../busca_frete_test_helper'

class BuscaFrete::PackageBuilderTest < ActiveSupport::TestCase
  setup { @setting = bf_client.setting }

  test 'normaliza itens e rejeita lixo' do
    items = BuscaFrete::PackageBuilder.normalize_items([{ 'product_id' => '10', 'variant_id' => '20', 'quantity' => '2', 'grams' => '300', 'price_cents' => '5990' }])
    assert_equal [{ 'product_id' => '10', 'variant_id' => '20', 'quantity' => 2, 'grams' => 300, 'price_cents' => 5990 }], items
    assert_raises(BuscaFrete::PackageBuilder::InvalidItems) { BuscaFrete::PackageBuilder.normalize_items([]) }
    assert_raises(BuscaFrete::PackageBuilder::InvalidItems) { BuscaFrete::PackageBuilder.normalize_items([{ 'product_id' => 'abc' }]) }
    assert_raises(BuscaFrete::PackageBuilder::InvalidItems) { BuscaFrete::PackageBuilder.normalize_items([{ 'product_id' => '1', 'quantity' => 0 }]) }
    assert_raises(BuscaFrete::PackageBuilder::InvalidItems) { BuscaFrete::PackageBuilder.normalize_items(Array.new(101) { { 'product_id' => '1' } }) }
  end

  test 'soma pesos e alturas, usa maior comprimento/largura' do
    items = [
      { 'product_id' => '1', 'quantity' => 2, 'grams' => 400, 'price_cents' => 1000 },
      { 'product_id' => '2', 'quantity' => 1, 'grams' => 1000, 'price_cents' => 5000 }
    ]
    dims = { '1' => { 'length' => '30', 'width' => '20', 'height' => '5' }, '2' => { 'length' => '10', 'width' => '25', 'height' => '8' } }
    pkg = BuscaFrete::PackageBuilder.new(@setting, dims).build(items)
    assert_equal BigDecimal('1.8'), pkg.weight_kg
    assert_equal 30, pkg.length_cm
    assert_equal 25, pkg.width_cm
    assert_equal 18, pkg.height_cm
    assert_equal BigDecimal('70'), pkg.value
  end

  test 'produto sem peso e sem dimensões usa o padrão e respeita mínimos' do
    pkg = BuscaFrete::PackageBuilder.new(@setting, {}).build([{ 'product_id' => '1', 'quantity' => 1, 'grams' => 0, 'price_cents' => 0 }])
    assert_equal BigDecimal('0.3'), pkg.weight_kg
    assert_equal 16, pkg.length_cm
    assert_equal 11, pkg.width_cm
    assert_equal 2, pkg.height_cm
  end
end
