require_relative '../../../busca_frete_test_helper'

class BuscaFrete::Providers::MandaeTest < ActiveSupport::TestCase
  URL = 'https://sandbox.api.mandae.com.br/v2/postalcodes/01310100/rates'.freeze

  test 'cota pelo CEP de destino com token no Authorization' do
    cred = bf_credential(bf_client, 'mandae', environment: 'sandbox')
    stub_request(:post, URL)
      .with(headers: { 'Authorization' => 'mandae-token' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: {
        postalCode: '01310100',
        shippingServices: [{ name: 'Econômico', price: 12.9, days: 6 }, { name: 'Rápido', price: 19.5, days: 2 }]
      }.to_json)

    services = BuscaFrete::Providers.build(cred).quote(origin_cep: '14800000', destination_cep: '01310100', package: sample_package)

    assert_equal %w[Econômico Rápido], services.map(&:name)
    assert_equal 'Mandaê', services.first.carrier
    assert_requested(:post, URL) { |req| JSON.parse(req.body)['declaredValue'] == 150.0 }
  end
end
