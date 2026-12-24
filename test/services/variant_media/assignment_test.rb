require 'test_helper'
require_relative 'fake_gql'

class VariantMedia::AssignmentTest < ActiveSupport::TestCase
  def product(**) = VariantMedia::ShopifyApi.new(nil, gql: VariantMedia::FakeGql.new(product: VariantMedia::FakeGql.product(**))).product(10)

  def automatic(method, **) = VariantMedia::Assignment.automatic(product(**), method:)['valores']

  test 'by order: the variant photo opens the group and the next ones belong to it' do
    assert_equal({ 'CHERRY' => [1, 2, 3], 'MARROM' => [4, 5, 6] }, automatic('ordem'))
    assert_equal({ 'CHERRY' => [4, 5, 6], 'MARROM' => [2, 3] }, automatic('ordem', starts: { 'CHERRY' => 4, 'MARROM' => 2 }), 'foto antes do primeiro grupo fica sem cor')
  end

  test 'by order: skips when a color has no photo of its own' do
    error = assert_raises(VariantMedia::Assignment::Invalid) { automatic('ordem', starts: { 'CHERRY' => 1, 'MARROM' => nil }) }
    assert_match 'MARROM', error.message
    assert_raises(VariantMedia::Assignment::Invalid) { automatic('ordem', starts: { 'CHERRY' => 1, 'MARROM' => 1 }) }
    assert_raises(VariantMedia::Assignment::Invalid) { automatic('ordem', starts: { 'CHERRY' => 1 }) }
  end

  test 'by name: uses alt or file name, without accents, and the longest name wins' do
    media = [['Calça azul claro', 'https://cdn/1.jpg'], ['', 'https://cdn/calca_AZUL_2.jpg?v=1'], ['detalhe', 'https://cdn/3.jpg']]
    assert_equal({ 'AZUL' => [2], 'Azul Claro' => [1] }, automatic('nomes', starts: { 'AZUL' => nil, 'Azul Claro' => nil }, media:))
    assert_raises(VariantMedia::Assignment::Invalid) { automatic('nomes') }
  end

  test 'build keeps only photos and values of the product, in the chosen order' do
    built = VariantMedia::Assignment.build(product, option_name: 'Cor', values: { 'CHERRY' => ['3', 1, 99, 3], 'MARROM' => [], 'ROSA' => [2] })
    assert_equal({ 'opcao' => 'Cor', 'valores' => { 'CHERRY' => [3, 1] } }, built)
    assert_raises(VariantMedia::Assignment::Invalid) { VariantMedia::Assignment.build(product, option_name: 'Estampa', values: {}) }
  end

  test 'by SKU, and automatic falls back from name to SKU to order' do
    media = [['', 'https://cdn/850-cherry-38_1.jpg'], ['850 marrom 36', 'https://cdn/2.jpg'], ['detalhe', 'https://cdn/3.jpg']]
    skus = { 'CHERRY' => [1], 'MARROM' => [2] }
    assert_equal skus, automatic('sku', starts: { 'CHERRY' => nil, 'MARROM' => nil }, media:)
    assert_match 'SKU de CHERRY', assert_raises(VariantMedia::Assignment::Invalid) { automatic('sku') }.message
    assert_equal skus, automatic('automatico', starts: { 'CHERRY' => nil, 'MARROM' => nil }, media:)
    assert_equal({ 'CHERRY' => [1, 2, 3], 'MARROM' => [4, 5, 6] }, automatic('automatico'))
  end

  test 'photos can also depend on another option' do
    built = VariantMedia::Assignment.build(product, option_name: 'Cor', values: { 'CHERRY' => [1, 2] },
                                                    others: { 'Tamanho' => { '36' => [1, 99], '38' => [] }, 'Cor' => { 'CHERRY' => [5] } })
    assert_equal({ 'opcao' => 'Cor', 'valores' => { 'CHERRY' => [1, 2] }, 'outras' => { 'Tamanho' => { '36' => [1] } } }, built)
  end

  test 'swatch settings accept only known choices and real colors' do
    merged = VariantMedia::Settings.merge(VariantMedia::Settings::IMAGES, {}, { formato: 'retrato', tamanho: 'enorme', cores: { ' AZUL ' => '#0033FF', 'X' => 'red;}' } })
    assert_equal ['retrato', 'm', { 'azul' => '#0033ff' }], merged.values_at('formato', 'tamanho', 'cores')
  end

  test 'settings ignore unknown keys and keep what was saved' do
    merged = VariantMedia::Settings.merge(VariantMedia::Settings::COLLECTION, { 'ativo' => true, 'x' => 1 }, { misturar: 'false', opcoes: ['Cor ', ''] })
    assert_equal [true, false, ['Cor'], true], merged.values_at('ativo', 'misturar', 'opcoes', 'ocultar_esgotados')
    assert_not merged.key?('x')
  end
end
