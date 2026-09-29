require_relative '../../../busca_frete_test_helper'

class BuscaFrete::Providers::FrenetTest < ActiveSupport::TestCase
  URL = 'https://api.frenet.com.br/shipping/quote'.freeze

  setup { @cred = bf_credential(bf_client, 'frenet') }

  def quote = BuscaFrete::Providers.build(@cred).quote(origin_cep: '14800000', destination_cep: '01310100', package: sample_package)

  test 'normaliza serviços e ignora os com erro' do
    stub_request(:post, URL)
      .with(headers: { 'token' => 'frenet-token' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: {
        ShippingSevicesArray: [
          { ServiceCode: '03220', ServiceDescription: 'SEDEX', Carrier: 'Correios', ShippingPrice: '25.40', DeliveryTime: '3', Error: false },
          { ServiceCode: 'X', ServiceDescription: 'Jadlog', Carrier: 'Jadlog', Error: true, Msg: 'CEP não atendido' }
        ]
      }.to_json)

    services = quote

    assert_equal 1, services.size
    assert_equal BigDecimal('25.40'), services.first.price
    assert_equal 3, services.first.days
    assert_equal 'frenet', services.first.provider
    assert_requested(:post, URL) do |req|
      body = JSON.parse(req.body)
      body['SellerCEP'] == '14800000' && body['ShippingItemArray'][0]['Weight'] == 0.5
    end
  end

  test 'HTTP de erro vira Providers::Error com status' do
    stub_request(:post, URL).to_return(status: 401, body: 'unauthorized')
    error = assert_raises(BuscaFrete::Providers::Error) { quote }
    assert_equal 401, error.http_status
  end

  test 'timeout vira Providers::Error' do
    stub_request(:post, URL).to_timeout
    assert_raises(BuscaFrete::Providers::Error) { quote }
  end

  test 'test_connection devolve ok e serviços' do
    stub_request(:post, URL)
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { ShippingSevicesArray: [{ ServiceCode: '1', ServiceDescription: 'PAC', Carrier: 'Correios', ShippingPrice: 10, DeliveryTime: 5, Error: false }] }.to_json)
    ok, message, services = BuscaFrete::Providers.build(@cred).test_connection(origin_cep: '14800000')
    assert ok
    assert_match(/1 serviço/, message)
    assert_equal 1, services.size
  end
end
