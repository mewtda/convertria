require_relative '../../busca_frete_test_helper'

class BuscaFrete::ProductDimensionsTest < ActiveSupport::TestCase
  setup do
    @client = bf_client
    @url = "https://#{@client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json"
  end

  test 'busca metafields e guarda em cache' do
    stub = stub_request(:post, @url).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: {
      data: { nodes: [{ id: 'gid://shopify/Product/1', length: { value: '30' }, width: nil, height: { value: '4.5' } }] }
    }.to_json)

    2.times do
      dims = BuscaFrete::ProductDimensions.fetch(@client, %w[1 1])
      assert_equal({ 'length' => '30', 'width' => nil, 'height' => '4.5' }, dims['1'])
    end
    assert_requested stub, times: 1
  end

  test 'falha da Admin API devolve vazio (usa padrão)' do
    stub_request(:post, @url).to_return(status: 500)
    assert_equal({}, BuscaFrete::ProductDimensions.fetch(@client, %w[1]))
  end
end
