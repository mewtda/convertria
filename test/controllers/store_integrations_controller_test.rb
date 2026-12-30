require 'test_helper'

# Menu Integrações: cards por plataforma (como no Tiny) e uma tela de configuração para cada uma.
class StoreIntegrationsControllerTest < ActionDispatch::IntegrationTest
  def build_user(admin: false, client: nil)
    profile_id = admin ? Profile::ADMIN : Profile::USER
    Profile.find_or_create_by!(id: profile_id) { |p| p.name = admin ? 'Admin' : 'User' }
    User.create!(
      name: 'User', email: "user-#{SecureRandom.hex(4)}@example.com",
      password: 'password123', password_confirmation: 'password123',
      profile_id: profile_id, client: client
    )
  end

  def build_client(**attrs)
    Client.create!(name: 'Loja Teste', email: "loja-#{SecureRandom.hex(4)}@example.com", **attrs)
  end

  test 'admin sees one card per integration, with its status' do
    client = build_client(meta_access_token: 'tok', meta_ad_account_id: 'act_1')
    sign_in build_user(admin: true)

    get store_integrations_path(client_id: client.id)

    assert_response :success
    %w[shopify nuvemshop whatsapp meta google tiny].each do |key|
      assert_select ".integ-card[href='#{store_integration_path(key, client_id: client.id)}']"
    end
    assert_select ".integ-card[href*='/integracoes/meta'] .integ-card__status--ok", text: 'Conectado'
    assert_select ".integ-card[href*='/integracoes/shopify'] .integ-card__status--ok", count: 0
  end

  test 'admin uses the client picked in the header when no client_id is given' do
    client = build_client(name: 'Loja Escolhida')
    admin = build_user(admin: true)
    sign_in admin
    post update_selected_client_path, params: { client_id: client.id }

    get store_integrations_path

    assert_response :success
    assert_match 'Loja Escolhida', response.body
  end

  test 'a store user sees the integrations of their own store, without Tiny' do
    client = build_client(name: 'Minha Loja')
    build_client(name: 'Outra Loja')
    sign_in build_user(client: client)

    get store_integrations_path(client_id: Client.find_by!(name: 'Outra Loja').id)

    assert_response :success
    assert_match 'Minha Loja', response.body
    assert_no_match 'Outra Loja', response.body
    assert_select ".integ-card[href*='/integracoes/tiny']", count: 0
    get store_integration_path('tiny')
    assert_response :not_found
  end

  test 'each integration has its own page with only its fields' do
    client = build_client
    sign_in build_user(admin: true)

    get store_integration_path('whatsapp', client_id: client.id)

    assert_response :success
    assert_select '#client_whatsapp_cloud_phone_number_id'
    assert_select '#client_meta_ad_account_id', count: 0
    assert_select '#client_shopify_shop_url', count: 0

    get store_integration_path('shopify', client_id: client.id)
    assert_select '#client_shopify_shop_url'
    assert_select '#client_shopify_api_secret'

    get store_integration_path('nada', client_id: client.id)
    assert_response :not_found
  end

  test 'saving an integration keeps blank secrets and goes back to its page' do
    client = build_client(meta_access_token: 'existing-token')
    sign_in build_user(admin: true)

    patch store_integration_path('meta', client_id: client.id),
          params: { client: { meta_ad_account_id: 'act_9', meta_access_token: '', name: 'Trocado' } }

    assert_redirected_to store_integration_path('meta', client_id: client.id)
    client.reload
    assert_equal 'act_9', client.meta_ad_account_id
    assert_equal 'existing-token', client.meta_access_token
    assert_equal 'Loja Teste', client.name, 'a tela de uma integração só mexe nos campos dela'
  end

  test 'a store user cannot set the admin-only Shopify app fields' do
    client = build_client
    sign_in build_user(client: client)

    patch store_integration_path('shopify'),
          params: { client: { shopify_shop_url: 'loja.myshopify.com', shopify_api_secret: 'segredo' } }

    assert_redirected_to store_integration_path('shopify')
    client.reload
    assert_equal 'loja.myshopify.com', client.shopify_shop_url
    assert_nil client.shopify_api_secret
  end

  test 'the client page keeps only the Geral and Usuários tabs' do
    client = build_client
    admin = build_user(admin: true, client: client)
    sign_in admin

    get edit_client_path(client)

    assert_response :success
    assert_select '[data-tab]', 2
    assert_select "[data-tab='geral']"
    assert_select "[data-tab='usuarios']"
    assert_select '#client_whatsapp_cloud_phone_number_id', count: 0
    assert_select '#client_plan_name'
    assert_select "a[href='#{store_integrations_path(client_id: client.id)}']"
  end

  test 'the sidebar has an Integrações menu' do
    client = build_client
    sign_in build_user(client: client)

    get store_integrations_path

    assert_select "a.crm-sidebar__link[href='#{store_integrations_path}']", text: /Integrações/
  end

  test 'the footer shows the Shopify and Nuvemshop partner badges' do
    sign_in build_user(client: build_client)

    get store_integrations_path

    assert_select '.crm-footer img[alt="Shopify Partner"]'
    assert_select '.crm-footer img[alt="Nuvemshop Next Partner"]'
  end

  test 'store users see simple steps; the technical Shopify fields are only for the Convertria team' do
    client = build_client
    sign_in build_user(client: client)

    get store_integration_path('shopify')

    assert_select '.integ-steps'
    assert_select '#client_shopify_shop_url'
    assert_select '#client_shopify_api_secret', count: 0
    assert_select '#client_cart_link_domain', count: 0
    assert_select '.integ-advanced', count: 0
    assert_match 'chame o suporte', response.body
  end

  test 'Salvar e conectar saves and opens the platform authorization' do
    client = build_client(shopify_api_key: 'key', shopify_api_secret: 'secret')
    sign_in build_user(admin: true)

    patch store_integration_path('shopify', client_id: client.id),
          params: { connect: '1', client: { shopify_shop_url: 'loja.myshopify.com' } }

    assert_redirected_to client_shopify_auth_path(client, shop: 'loja.myshopify.com')
    assert_equal 'loja.myshopify.com', client.reload.shopify_shop_url
  end

  test 'the page has Integrações and Addons tabs, opening on Integrações' do
    client = build_client
    sign_in build_user(admin: true)

    get store_integrations_path(client_id: client.id)

    assert_response :success
    assert_select '.pa-tab.is-active', text: /Integrações/
    assert_select ".pa-tab[href='#{store_integrations_path(aba: 'addons', client_id: client.id)}']", text: /Addons/
    assert_select '.integ-addon', count: 0
  end

  test 'store users only see the Shopify app modules, without buttons' do
    client = build_client(shopify_api_key: 'k', shopify_api_secret: 's', shopify_shop_url: 'loja-x.myshopify.com', shopify_app_modules: %w[pre_venda])
    sign_in build_user(client: client)

    get store_integrations_path(aba: 'addons')

    assert_response :success
    assert_select '.pa-tab.is-active', text: /Addons/
    assert_select 'a.integ-card', count: 0
    assert_select 'div.integ-addon', Client::SHOPIFY_APP_MODULES.size
    assert_select 'div.integ-addon', text: /Notas de Entrada/
    assert_select 'div.integ-addon', text: /Venda entre filiais/, count: 0
    assert_select 'div.integ-addon', text: /Pré-venda/ do
      assert_select '.integ-card__status--ok', text: 'Ativo'
    end
    assert_select 'div.integ-addon', text: /De volta ao estoque/ do
      assert_select '.integ-card__status', text: 'Desativado'
    end
    assert_select 'div.integ-addon form, div.integ-addon button', count: 0
  end

  test 'the Mewtda team turns modules on and off, only for Shopify stores with their own app' do
    client = build_client(shopify_api_key: 'k', shopify_api_secret: 's', shopify_shop_url: 'loja-y.myshopify.com')
    other = build_client
    sign_in build_user(admin: true)

    patch toggle_store_addon_path('de_volta_ao_estoque', active: true, client_id: client.id)
    assert_redirected_to store_integrations_path(aba: 'addons', client_id: client.id)
    assert_equal %w[de_volta_ao_estoque], client.reload.shopify_app_modules

    get store_integrations_path(aba: 'addons', client_id: client.id)
    assert_select 'div.integ-addon', text: /De volta ao estoque/ do
      assert_select 'button', text: 'Desativar'
    end

    patch toggle_store_addon_path('de_volta_ao_estoque', active: false, client_id: client.id)
    assert_empty client.reload.shopify_app_modules

    patch toggle_store_addon_path('pre_venda', active: true, client_id: other.id)
    assert_response :forbidden
    get store_integrations_path(aba: 'addons', client_id: other.id)
    assert_select '.integ-card__status', text: 'Só para lojas Shopify', count: Client::SHOPIFY_APP_MODULES.size
    assert_select 'div.integ-addon button', count: 0
  end
end
