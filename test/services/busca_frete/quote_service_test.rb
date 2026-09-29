require_relative '../../busca_frete_test_helper'

class BuscaFrete::QuoteServiceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  FRENET_OK = { ShippingSevicesArray: [{ ServiceCode: '03298', ServiceDescription: 'PAC', Carrier: 'Correios', ShippingPrice: '20.00', DeliveryTime: '7', Error: false }] }.to_json

  setup do
    @client = bf_client(quota_limit: 100)
    @client.setting.update!(origin_cep: '14800000')
    bf_credential(@client, 'frenet')
    stub_request(:post, %r{/admin/api/.+/graphql.json}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { data: { nodes: [] } }.to_json)
    @params = { origin: 'product', cep: '01310-100', items: [{ 'product_id' => '1', 'variant_id' => '2', 'quantity' => 1, 'grams' => 500, 'price_cents' => 10_000 }] }
  end

  def call(params = @params, visitor: 'vid-1') = BuscaFrete::QuoteService.call(client: @client, params: params, visitor: visitor)

  def stub_frenet(**response)
    stub_request(:post, 'https://api.frenet.com.br/shipping/quote').to_return(**{ status: 200, headers: { 'Content-Type' => 'application/json' }, body: FRENET_OK }.merge(response))
  end

  test 'sucesso: devolve opções, conta cotação e registra tentativa + provedor' do
    stub_frenet
    result = call
    assert_equal 200, result.status
    assert_equal 'PAC', result.body[:options].first[:name]
    assert_equal '01310-100', result.body[:cep_formatted]

    attempt = @client.quote_attempts.last
    assert_equal 'success', attempt.outcome
    assert attempt.counted
    assert_equal 1, attempt.options_count
    assert_equal 1, @client.reload.quotes_used
    provider = attempt.provider_results.sole
    assert provider.ok
    assert_equal 1, provider.services_count
  end

  test 'mesma consulta vira cache_hit e não conta' do
    stub_frenet
    call
    result = call
    assert_equal 'PAC', result.body[:options].first[:name]
    assert_equal %w[success cache_hit], @client.quote_attempts.order(:id).pluck(:outcome)
    assert_equal 1, @client.reload.quotes_used
  end

  test 'provedor fora do ar: all_providers_failed, não conta, registra erro' do
    stub_frenet(status: 503, body: 'down')
    result = call
    assert_equal [], result.body[:options]
    attempt = @client.quote_attempts.last
    assert_equal 'all_providers_failed', attempt.outcome
    assert_not attempt.counted
    assert_equal 503, attempt.provider_results.sole.http_status
    assert_equal 0, @client.reload.quotes_used
  end

  test 'sem opções conta cotação' do
    stub_frenet(body: { ShippingSevicesArray: [] }.to_json)
    call
    assert_equal 'no_options', @client.quote_attempts.last.outcome
    assert_equal 1, @client.reload.quotes_used
  end

  test 'CEP inválido não chama provedor' do
    result = call(@params.merge(cep: '123'))
    assert_equal 422, result.status
    assert_equal 'invalid_cep', @client.quote_attempts.last.outcome
  end

  test 'itens inválidos' do
    result = call(@params.merge(items: [{ 'product_id' => 'x' }]))
    assert_equal 422, result.status
    assert_equal 'invalid_request', @client.quote_attempts.last.outcome
  end

  test 'cota esgotada esconde e registra' do
    @client.update!(quotes_used: 100, status: 'quota_exceeded')
    result = call
    assert_equal({ hidden: true }, result.body)
    assert_equal 'quota_exceeded', @client.quote_attempts.last.outcome
  end

  test 'loja sem CEP de origem ou sem provedor fica inativa' do
    @client.setting.update!(origin_cep: nil)
    assert_equal({ hidden: true }, call.body)
    assert_equal 'inactive', @client.quote_attempts.last.outcome
  end

  test 'limite por visitante, não por loja' do
    travel_to Time.zone.local(2026, 9, 28, 12, 0, 5)
    stub_frenet
    BuscaFrete::QuoteService::VISITOR_LIMIT_PER_MINUTE.times { call(visitor: 'bot') }
    assert_equal 429, call(visitor: 'bot').status
    assert_equal 'rate_limited', @client.quote_attempts.last.outcome
    assert_equal 200, call(visitor: 'cliente-de-verdade').status
  end

  test 'requisição idêntica em andamento: espera o resultado da primeira e não conta de novo' do
    stub_frenet
    items = BuscaFrete::PackageBuilder.normalize_items(@params[:items])
    key = BuscaFrete::QuoteService.new(client: BuscaFrete::Client.find(@client.id), params: @params, visitor: 'x').send(:cache_key, items)
    BuscaFrete.cache.write("#{key}:lock", 1, expires_in: 15.seconds)
    Thread.new { sleep 0.3; BuscaFrete.cache.write(key, { options: [{ name: 'PAC' }] }, expires_in: 1.minute) }

    result = call
    assert_equal 'PAC', result.body[:options].first[:name]
    assert_equal 'cache_hit', @client.quote_attempts.last.outcome
    assert_equal 0, @client.reload.quotes_used
    assert_not_requested :post, 'https://api.frenet.com.br/shipping/quote'
  end

  test 'trava é liberada depois da cotação' do
    stub_frenet
    call
    items = BuscaFrete::PackageBuilder.normalize_items(@params[:items])
    key = BuscaFrete::QuoteService.new(client: BuscaFrete::Client.find(@client.id), params: @params, visitor: 'x').send(:cache_key, items)
    assert_nil BuscaFrete.cache.read("#{key}:lock")
  end
end
