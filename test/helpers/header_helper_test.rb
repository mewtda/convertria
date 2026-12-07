require 'test_helper'

class HeaderHelperTest < ActionView::TestCase
  include SidebarHelper
  def build_user(admin: false, affiliate: false, client: nil)
    profile_id =
      if admin then Profile::ADMIN
      elsif affiliate then Profile::AFFILIATE
      else Profile::USER
      end
    Profile.find_or_create_by!(id: profile_id) { |p| p.name = profile_id.to_s }

    User.create!(
      name: 'User', email: "user-#{SecureRandom.hex(4)}@example.com",
      password: 'password123', password_confirmation: 'password123',
      profile_id: profile_id, client: client, utm_code: affiliate ? SecureRandom.hex(4) : nil
    )
  end

  test 'affiliate only sees Meus Eventos' do
    user = build_user(affiliate: true)

    items = searchable_nav_items(user)

    assert_equal ['Meus Eventos'], items.map { |i| i[:label] }
  end

  test 'common user without a client does not see Vendas e metas' do
    user = build_user

    labels = searchable_nav_items(user).map { |i| i[:label] }

    refute_includes labels, 'Vendas e metas'
    assert_includes labels, 'Tráfego do site'
    assert_includes labels, 'Pedidos'
    assert_includes labels, 'Configurações'
  end

  test 'common user with a client sees Vendas e metas' do
    client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    user = build_user(client: client)

    assert_includes searchable_nav_items(user).map { |i| i[:label] }, 'Vendas e metas'
  end

  test 'admin sees admin-only items and Vendas e metas even without a client' do
    admin = build_user(admin: true)

    labels = searchable_nav_items(admin).map { |i| i[:label] }

    assert_includes labels, 'Vendas e metas'
    assert_includes labels, 'Usuários'
    assert_includes labels, 'Perfis'
    assert_includes labels, 'Sidekiq'
    assert_includes labels, 'Try-On Virtual'
    refute_includes labels, 'Configurações'
  end

  test 'every item has a label, url and icon' do
    admin = build_user(admin: true)

    searchable_nav_items(admin).each do |item|
      assert item[:label].present?
      assert item[:url].present?
      assert item[:icon].present?
      assert item[:desc].present?
    end
  end

  test 'platform_icon shows the store platform next to the client name' do
    nuvem = Client.new(name: 'Aylla', nuvemshop_store_url: 'shopaylla2.lojavirtualnuvem.com.br')
    shopify = Client.new(name: 'Dunas', shopify_shop_url: 'dunas.myshopify.com')

    assert_includes platform_icon(nuvem), 'crm-platform-icon--nuvemshop'
    assert_includes platform_icon(nuvem), 'title="Nuvemshop"'
    assert_includes platform_icon(shopify), 'fa-shopify'
    assert_equal '', platform_icon(Client.new(name: 'Sem loja'))
    assert_equal '', platform_icon(nil)
  end
end
