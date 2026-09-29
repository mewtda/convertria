require_relative '../../busca_frete_test_helper'

class BuscaFrete::RulesEngineTest < ActiveSupport::TestCase
  def svc(provider, code, name, price, days)
    BuscaFrete::Providers::Service.new(provider: provider, code: code, carrier: 'Correios', name: name,
                                       price: BigDecimal(price), days: days)
  end

  setup do
    @setting = bf_client.setting
    @services = [svc('frenet', '03298', 'PAC', '20.00', 7), svc('frenet', '03220', 'SEDEX', '35.00', 2),
                 svc('mandae', 'eco', 'Econômico', '18.00', 9)]
    @monday = Date.new(2026, 9, 28)
  end

  def apply(invoice = '100') = BuscaFrete::RulesEngine.new(@setting, today: @monday).apply(@services, invoice_value: BigDecimal(invoice))

  test 'ordena por preço e formata' do
    options = apply[:options]
    assert_equal %w[mandae:eco frenet:03298 frenet:03220], options.map { _1[:id] }
    assert_equal 'R$ 18,00', options.first[:price_formatted]
    assert_equal 'Até 9 dias úteis', options.first[:delivery_label]
  end

  test 'oculta e renomeia serviços' do
    @setting.update!(hidden_services: ['mandae:eco'], service_renames: { 'frenet:03220' => 'Entrega Expressa' })
    options = apply[:options]
    assert_equal ['PAC', 'Entrega Expressa'], options.map { _1[:name] }
  end

  test 'acréscimos de prazo e preço (fixo + %)' do
    @setting.update!(extra_days: 2, extra_price_fixed: 5, extra_price_percent: 10)
    first = apply[:options].first
    assert_equal 11, first[:delivery_days]
    assert_in_delta 24.80, first[:price]
  end

  test 'frete grátis acima do valor mínimo zera a opção mais barata' do
    @setting.update!(free_shipping_threshold: 199, free_shipping_label: 'Grátis!')
    assert_not apply('150')[:free_shipping_applied]
    result = apply('199')
    assert result[:free_shipping_applied]
    assert_equal 'Grátis!', result[:options].first[:price_formatted]
    assert_equal 0.0, result[:options].first[:price]
  end

  test 'modos de exibição' do
    @setting.update!(display_mode: 'cheapest')
    assert_equal ['mandae:eco'], apply[:options].map { _1[:id] }
    @setting.update!(display_mode: 'fastest')
    assert_equal ['frenet:03220'], apply[:options].map { _1[:id] }
    @setting.update!(display_mode: 'cheapest_and_fastest')
    assert_equal %w[mandae:eco frenet:03220], apply[:options].map { _1[:id] }
  end

  test 'prazo como data pula fim de semana' do
    @setting.update!(delivery_format: 'date')
    sedex = apply[:options].find { _1[:id] == 'frenet:03220' }
    assert_equal 'Chega até 30/09', sedex[:delivery_label]
    pac = apply[:options].find { _1[:id] == 'frenet:03298' }
    assert_equal 'Chega até 07/10', pac[:delivery_label]
  end

  test 'desconto não deixa preço negativo' do
    @setting.update!(extra_price_fixed: -50)
    assert(apply[:options].all? { _1[:price] >= 0 })
  end
end
