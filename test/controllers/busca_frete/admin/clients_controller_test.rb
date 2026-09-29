require_relative '../../../busca_frete_test_helper'

class BuscaFrete::Admin::ClientsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @admin = users(:one)
    @admin.update_columns(profile_id: Profile::ADMIN, name: "Admin Mewtda")
    sign_in @admin
    @client = bf_client
  end

  test 'lista e detalha' do
    get '/crm/busca_frete/clients'
    assert_response :success
    assert_includes response.body, @client.shop_domain
    get "/crm/busca_frete/clients/#{@client.id}"
    assert_response :success
  end

  test 'cria pacote personalizado e gera cobrança' do
    stub_request(:post, %r{graphql.json}).to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { data: { appSubscriptionCreate: { confirmationUrl: 'https://confirm', userErrors: [] } } }.to_json)
    post "/crm/busca_frete/clients/#{@client.id}/custom_plans", params: { quota_limit: '80.000', price_usd: '99,90' }
    plan = @client.custom_plans.last
    assert_equal 80_000, plan.quota_limit
    assert_equal BigDecimal('99.9'), plan.price_usd
    assert_equal 'https://confirm', plan.confirmation_url
  end

  test 'não admin não entra' do
    @admin.update_columns(profile_id: Profile::USER)
    get '/crm/busca_frete/clients'
    assert_response :redirect
  end
end
