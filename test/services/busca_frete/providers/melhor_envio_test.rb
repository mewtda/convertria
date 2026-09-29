require_relative '../../../busca_frete_test_helper'

class BuscaFrete::Providers::MelhorEnvioTest < ActiveSupport::TestCase
  RESPONSE = [
    { id: 1, name: 'PAC', price: '20.00', custom_price: '18.50', delivery_time: 7, custom_delivery_time: 8, company: { name: 'Correios' } },
    { id: 3, name: '.Package', error: 'Transportadora não atende este trecho.', company: { name: 'Jadlog' } }
  ].freeze
  PROD = 'https://www.melhorenvio.com.br/api/v2/me/shipment/calculate'.freeze

  test 'usa custom_price/custom_delivery_time e host de produção' do
    cred = bf_credential(bf_client, 'melhor_envio')
    stub_request(:post, PROD)
      .with(headers: { 'Authorization' => 'Bearer me-token' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: RESPONSE.to_json)

    services = BuscaFrete::Providers.build(cred).quote(origin_cep: '14800000', destination_cep: '01310100', package: sample_package)

    assert_equal 1, services.size
    assert_equal BigDecimal('18.50'), services.first.price
    assert_equal 8, services.first.days
    assert_equal 'Correios', services.first.carrier
    assert_requested(:post, PROD) { |req| req.headers['User-Agent'].include?('Busca Frete') }
  end

  test 'sandbox usa host de sandbox' do
    cred = bf_credential(bf_client, 'melhor_envio', environment: 'sandbox')
    stub = stub_request(:post, 'https://sandbox.melhorenvio.com.br/api/v2/me/shipment/calculate')
           .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: '[]')
    BuscaFrete::Providers.build(cred).quote(origin_cep: '14800000', destination_cep: '01310100', package: sample_package)
    assert_requested stub
  end
end
