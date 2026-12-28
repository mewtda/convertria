require_relative '../../shipping_test_helper'

class Shipping::QuoteTest < ActiveSupport::TestCase
  setup do
    @setting = shipping_setting
    stub_address
    stub_shopify
  end

  def quote(cep: '30130-010', items: [item], source: 'product', setting: @setting) = Shipping::Quote.new(setting, cep:, items:, source:).call

  test 'cota os serviços com o contrato e a DR que vêm da autenticação' do
    stub_correios
    result = quote

    assert_equal 'success', result.outcome
    assert_equal [['PAC', 18.39, 'Até 6 dias úteis'], ['SEDEX', 24.9, 'Até 2 dias úteis']], result.options.map { |o| o.values_at(:name, :price, :delivery_label) }
    assert_equal 'Savassi, Belo Horizonte - MG', result.address
    assert_requested(:get, %r{/preco/v1/nacional/03220}, query: hash_including('nuContrato' => '9912', 'nuDR' => '20', 'cepOrigem' => '32433022'))
    assert_equal %w[success product 30130010], @setting.client.shipping_quotes.sole.values_at(:outcome, :source, :cep)
  end

  test 'um serviço fora da área não derruba os outros nem fica guardado como resposta completa' do
    @setting.update!(correios_services: %w[03220 03298 04804])
    stub_correios
    hoje = stub_request(:get, %r{/preco/v1/nacional/04804}).to_return(status: 400, body: '{}')

    assert_equal %w[PAC SEDEX], quote.options.pluck(:name)
    quote
    assert_requested hoje, times: 2
  end

  test 'a mesma consulta sai do cache' do
    stub_correios
    2.times { quote }
    assert_requested :get, %r{/preco/v1/nacional/03220}, times: 1
  end

  test 'Correios fora: taxa de backup da região, sem os acréscimos das regras' do
    stub_correios_down
    @setting.update!(extra_price_fixed: 10, extra_days: 3,
                     backup_rates: [backup('SEDEX', 39.9, 5, 'todas'), backup('SEDEX Sudeste', 25, 2, 'sudeste')])

    result = quote
    assert result.backup?
    assert_equal [['SEDEX Sudeste', 25.0, 'Até 2 dias úteis']], result.options.map { |o| o.values_at(:name, :price, :delivery_label) }
    assert_equal ['SEDEX'], quote(cep: '69005070').options.pluck(:name)
    assert_equal %w[backup backup], @setting.client.shipping_quotes.pluck(:outcome)
  end

  test 'Correios lentos: responde com a taxa de backup dentro do prazo do checkout' do
    stub_correios
    stub_request(:get, %r{/preco/v1/nacional/}).to_return { sleep 3; { body: '{}' } }
    started = Time.now
    with_deadline(0.5) { assert quote.backup? }
    assert_operator Time.now - started, :<, 2.5
  end

  test 'CEP que não existe não recebe taxa de backup' do
    stub_correios_down
    stub_address(erro: 'true')
    result = quote(cep: '99999999')
    assert_equal ['cep_not_found', []], [result.outcome, result.options]
  end

  test 'CEP incompleto e ViaCEP fora do ar' do
    assert_equal 'invalid_cep', quote(cep: '123').outcome
    stub_correios
    stub_request(:get, /viacep/).to_timeout
    assert_equal ['success', nil], quote.then { |r| [r.outcome, r.address] }
  end

  test 'usa as medidas dos metafields da loja, convertidas para centímetros' do
    stub_correios
    stub_shopify(nodes: [{ id: 'gid://shopify/Product/1', height: { value: '{"value":80.0,"unit":"MILLIMETERS"}' }, width: { value: '30' }, length: nil }])
    quote
    assert_requested(:get, %r{/preco/v1/nacional/03220}, query: hash_including('altura' => '8', 'largura' => '30', 'comprimento' => '16'))
  end

  def with_deadline(seconds)
    original = Shipping::Correios::DEADLINE
    silence_warnings { Shipping::Correios.const_set(:DEADLINE, seconds) }
    yield
  ensure
    silence_warnings { Shipping::Correios.const_set(:DEADLINE, original) }
  end
end

class Shipping::RegionTest < ActiveSupport::TestCase
  test 'região pelo começo do CEP' do
    { '01310100' => 'sudeste', '29055000' => 'sudeste', '40020000' => 'nordeste', '65010000' => 'nordeste', '66010000' => 'norte',
      '70040010' => 'centro_oeste', '76801000' => 'norte', '77001000' => 'norte', '78005000' => 'centro_oeste', '79002000' => 'centro_oeste',
      '80010000' => 'sul', '99010000' => 'sul' }.each { |cep, region| assert_equal region, Shipping::Region.for(cep), cep }
  end
end
