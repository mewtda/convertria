require_relative '../../busca_frete_test_helper'

class BuscaFrete::BillingTest < ActiveSupport::TestCase
  def graphql_url(client) = "https://#{client.shop_domain}/admin/api/#{BuscaFrete::API_VERSION}/graphql.json"

  def stub_active(client, subs)
    stub_request(:post, graphql_url(client)).with { |r| r.body.include?('activeSubscriptions') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { currentAppInstallation: { activeSubscriptions: subs } } }.to_json)
  end

  def stub_create(client, url = 'https://shopify/confirm')
    stub_request(:post, graphql_url(client)).with { |r| r.body.include?('partnerDevelopment') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { shop: { plan: { partnerDevelopment: false } } } }.to_json)
    stub_request(:post, graphql_url(client)).with { |r| r.body.include?('appSubscriptionCreate') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { appSubscriptionCreate: { confirmationUrl: url, userErrors: [] } } }.to_json)
  end

  test 'subscribe cria assinatura de teste em dev store e devolve o link de confirmação' do
    client = bf_client(status: 'pending_plan', plan_key: nil, quota_limit: 0, dev_store: true)
    stub_create(client)

    assert_equal 'https://shopify/confirm', BuscaFrete::Billing.subscribe(client, 'profissional')
    assert_requested(:post, graphql_url(client)) do |r|
      vars = JSON.parse(r.body)['variables']
      vars['name'] == 'Busca Frete Profissional' && vars['test'] == true &&
        vars['lineItems'][0]['plan']['appRecurringPricingDetails']['price']['amount'] == '19.9' &&
        vars['replacementBehavior'] == 'APPLY_IMMEDIATELY'
    end
  end

  test 'downgrade vale no próximo ciclo' do
    client = bf_client(plan_key: 'avancado', quota_limit: 25_000)
    stub_create(client, 'u')
    BuscaFrete::Billing.subscribe(client, 'basico')
    assert_requested(:post, graphql_url(client)) { |r| JSON.parse(r.body)['variables']['replacementBehavior'] == 'APPLY_ON_NEXT_BILLING_CYCLE' }
    assert_equal 'basico', client.reload.pending_plan_key
  end

  test 'sync ativa o plano, abre ciclo e zera uso' do
    client = bf_client(status: 'pending_plan', plan_key: nil, quota_limit: 0, quotes_used: 3, cycle_ends_at: nil)
    stub_active(client, [{ id: 'gid://shopify/AppSubscription/1', name: 'Busca Frete Básico', status: 'ACTIVE',
                           currentPeriodEnd: 30.days.from_now.iso8601, createdAt: Time.current.iso8601 }])
    BuscaFrete::Billing.sync!(client)
    client.reload
    assert_equal 'active', client.status
    assert_equal 'basico', client.plan_key
    assert_equal 5000, client.quota_limit
    assert_equal 0, client.quotes_used
  end

  test 'sync no mesmo período não zera uso; período novo zera e reativa' do
    period_end = 20.days.from_now.change(usec: 0)
    client = bf_client(quotes_used: 5000, status: 'quota_exceeded', cycle_ends_at: period_end)
    sub = { id: 'gid://shopify/AppSubscription/1', name: 'Busca Frete Básico', status: 'ACTIVE',
            currentPeriodEnd: period_end.iso8601, createdAt: 10.days.ago.iso8601 }
    stub_active(client, [sub])
    BuscaFrete::Billing.sync!(client)
    assert_equal 'quota_exceeded', client.reload.status

    WebMock.reset!
    stub_active(client, [sub.merge(currentPeriodEnd: (period_end + 30.days).iso8601)])
    BuscaFrete::Billing.sync!(client)
    client.reload
    assert_equal 'active', client.status
    assert_equal 0, client.quotes_used
  end

  test 'sem assinatura ativa: congela quem tinha plano' do
    client = bf_client
    stub_active(client, [])
    BuscaFrete::Billing.sync!(client)
    assert_equal 'frozen', client.reload.status
  end

  test 'sync reconhece pacote personalizado' do
    client = bf_client(status: 'pending_plan', plan_key: nil, quota_limit: 0, cycle_ends_at: nil)
    custom = client.custom_plans.create!(quota_limit: 80_000, price_usd: 99)
    stub_active(client, [{ id: 'gid://shopify/AppSubscription/9', name: custom.subscription_name, status: 'ACTIVE',
                           currentPeriodEnd: 30.days.from_now.iso8601, createdAt: Time.current.iso8601 }])
    BuscaFrete::Billing.sync!(client)
    client.reload
    assert_equal 'custom', client.plan_key
    assert_equal 80_000, client.quota_limit
    assert_equal 'accepted', custom.reload.status
  end

  test 'confere na hora se é dev store antes de cobrar' do
    client = bf_client(status: 'pending_plan', plan_key: nil, quota_limit: 0, dev_store: false)
    stub_create(client)
    stub_request(:post, graphql_url(client)).with { |r| r.body.include?('partnerDevelopment') }
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { data: { shop: { plan: { partnerDevelopment: true } } } }.to_json)
    BuscaFrete::Billing.subscribe(client, 'basico')
    assert_requested(:post, graphql_url(client)) { |r| r.body.include?('appSubscriptionCreate') && JSON.parse(r.body)['variables']['test'] == true }
    assert client.reload.dev_store
  end
end
