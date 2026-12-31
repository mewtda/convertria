require 'test_helper'

class StoreAvailabilitySettingsControllerTest < ActionDispatch::IntegrationTest
  def sign_in_as(name)
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    client = Client.create!(name:, email: "c-#{SecureRandom.hex(4)}@example.com")
    sign_in User.create!(name: 'User', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client:)
    client
  end

  def save(**fields) = patch(store_availability_settings_path, params: { store: fields })

  test 'mostra a aba, salva os dados e desliga' do
    client = sign_in_as('Fernanda Farah')
    get custom_automations_path(tab: 'store_availability')
    assert_response :success
    assert_includes response.body, 'Consultar Disponibilidade em loja'
    assert_includes response.body, 'Betania'

    save(store_name: 'Loja BH', whatsapp: '(31) 98888-7777')
    assert_redirected_to custom_automations_path(tab: 'store_availability')
    store = CustomAutomations::StoreAvailability.new(client).store
    assert_equal ['Loja BH', '(31) 98888-7777', 'Betania'], store.values_at('store_name', 'whatsapp', 'contact_name')

    post toggle_routine_custom_automations_path(kind: 'store_availability')
    assert_not CustomAutomations::StoreAvailability.new(client).enabled?
  end

  test 'recusa WhatsApp inválido e link que não é https' do
    client = sign_in_as('Fernanda Farah')
    save(whatsapp: '123')
    save(map_url: 'javascript:alert(1)')
    assert flash[:alert].present?
    assert_not CustomAutomationSetting.exists?(client:, kind: 'store_availability')
  end

  test 'outra loja não vê nem salva' do
    sign_in_as('Outra Loja')
    get custom_automations_path
    assert_not_includes response.body, 'Consultar Disponibilidade em loja'
    assert_no_difference(-> { CustomAutomationSetting.count }) { save(store_name: 'X') }
  end
end
