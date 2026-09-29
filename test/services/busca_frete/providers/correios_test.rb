require_relative '../../../busca_frete_test_helper'

class BuscaFrete::Providers::CorreiosTest < ActiveSupport::TestCase
  setup do
    @cred = bf_credential(bf_client, 'correios', credentials: BuscaFreteTestHelper::PROVIDER_CREDENTIALS['correios'].merge('services' => '03220'))
    @token = stub_request(:post, 'https://api.correios.com.br/token/v1/autentica/cartaopostagem')
             .with(basic_auth: %w[usuario codigo], body: { numero: '0079000000' }.to_json)
             .to_return(status: 201, headers: { 'Content-Type' => 'application/json' },
                        body: { token: 'tok', expiraEm: 1.hour.from_now.iso8601 }.to_json)
    stub_request(:get, %r{https://api.correios.com.br/prazo/v1/nacional/03220})
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { prazoEntrega: 2 }.to_json)
  end

  def quote(adapter = BuscaFrete::Providers.build(@cred))
    adapter.quote(origin_cep: '14800000', destination_cep: '01310100', package: sample_package)
  end

  test 'autentica, cota preço e prazo; preço com vírgula' do
    stub_request(:get, %r{https://api.correios.com.br/preco/v1/nacional/03220})
      .with(headers: { 'Authorization' => 'Bearer tok' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { pcFinal: '1.234,56' }.to_json)

    services = quote

    assert_equal 1, services.size
    assert_equal 'SEDEX', services.first.name
    assert_equal BigDecimal('1234.56'), services.first.price
    assert_equal 2, services.first.days
    assert_requested(:get, %r{https://api.correios.com.br/preco/v1/nacional/03220}) { |req| req.uri.query_values['psObjeto'] == '500' }
  end

  test 'preço com ponto decimal e token reaproveitado do cache' do
    stub_request(:get, %r{https://api.correios.com.br/preco/v1/nacional/03220})
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { pcFinal: '25.40' }.to_json)
    adapter = BuscaFrete::Providers.build(@cred)
    2.times { quote(adapter) }
    assert_requested @token, times: 1
    assert_equal BigDecimal('25.40'), quote(adapter).first.price
  end

  test 'um serviço fora do contrato não derruba os outros' do
    @cred.update!(credentials: @cred.credentials.merge('services' => '03220, 03298'))
    stub_request(:get, %r{/preco/v1/nacional/03220}).to_return(status: 400, body: '{"msgs":["Serviço não contratado"]}')
    stub_request(:get, %r{/preco/v1/nacional/03298}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { pcFinal: '18,90' }.to_json)
    stub_request(:get, %r{/prazo/v1/nacional/03298}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { prazoEntrega: 6 }.to_json)

    services = quote
    assert_equal ['PAC'], services.map(&:name)
  end

  test 'todos os serviços falhando levanta erro' do
    stub_request(:get, %r{/preco/v1/nacional/03220}).to_return(status: 400, body: 'x')
    assert_raises(BuscaFrete::Providers::Error) { quote }
  end
end
