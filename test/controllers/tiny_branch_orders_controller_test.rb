require 'test_helper'

# Venda entre filiais → compra: aba das automações personalizadas no CRM e módulo no app Shopify.
class TinyBranchOrdersControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "ff-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo', shopify_access_token: 'shpat',
                             shopify_app_modules: %w[pedidos_filial])
    matriz = @client.tiny_accounts.create!(name: '01 - Matriz', cnpj: '20203489000106')
    ecommerce = @client.tiny_accounts.create!(name: '03 - E-commerce', cnpj: '20203489000378')
    @order = @client.tiny_branch_orders.create!(source_account: ecommerce, tiny_account: matriz, sales_order_id: '376673884', sales_order_number: '7735',
                                                order_date: Date.new(2026, 12, 16), sales_status: 'Enviado', total: 1280, status: 'error',
                                                error_message: '25201511002621: sem produto com este código em 01 - Matriz.',
                                                items: [{ 'code' => '25201511002621', 'name' => 'Blusa', 'quantity' => '1', 'unit_value' => '1280.0' }])
  end

  def bearer
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, 'segredo', 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  def app_path(name = '', **params) = public_send("shopify_app_branch_orders#{name}_path", client_slug: @client.slug, **params)

  test 'CRM: aba com o pedido, o erro e o tentar de novo, que gera uma vez só' do
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
    get custom_automations_path(tab: 'tiny_branch_orders')
    assert_response :success
    ['Venda → Compra', '03 - E-commerce → 01 - Matriz', '7735', 'Tentar de novo', 'sem produto com este código'].each { |t| assert_includes response.body, t }

    assert_enqueued_jobs(1, only: CustomAutomations::BranchOrderJob) { 2.times { post run_tiny_branch_order_path(@order) } }
    assert_equal 'creating', @order.reload.status
  end

  test 'app Shopify: menu, lista pelo session token, gerar e ligar/desligar' do
    get app_path
    assert_response :success
    assert_select "s-app-nav s-link[href='#{app_path}']", text: 'Venda entre filiais'

    get app_path('_data')
    assert_response :unauthorized
    get app_path('_data'), headers: bearer
    body = response.parsed_body
    assert_equal [true, '7735', 'error', true], [body['enabled'], *body['orders'].sole.values_at('number', 'status', 'creatable')]

    assert_enqueued_jobs(1, only: CustomAutomations::BranchOrderJob) { post app_path('_run', id: @order.id), headers: bearer, as: :json }
    post app_path('_toggle'), headers: bearer, as: :json
    assert_equal false, response.parsed_body['enabled']
  end

  test 'webhook do Tiny: endereço assinado por empresa, lê o id do pedido em qualquer formato' do
    account = @order.source_account
    url = tiny_webhook_path(token: CustomAutomations::BranchOrder.webhook_token(account))
    [{ pedidos: [{ id: 376_673_884 }] }, { dados: { id: '376673884', codigoSituacao: 'enviado' } }].each do |body|
      assert_enqueued_with(job: CustomAutomations::BranchOrderWebhookJob, args: [account.id, ['376673884']]) { post url, params: body, as: :json }
      assert_response :ok
    end
    post url, params: { dados: { id: '376673884' }.to_json }
    assert_response :ok

    post tiny_webhook_path(token: 'falso'), params: { id: 1 }, as: :json
    assert_response :not_found
  end
end
