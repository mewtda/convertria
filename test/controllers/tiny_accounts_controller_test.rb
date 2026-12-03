require 'test_helper'

class TinyAccountsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'Loja', email: "l-#{SecureRandom.hex(4)}@example.com")
    @account = @client.tiny_accounts.create!(name: '01', cnpj: '11.222.333/0001-44', api_token: 'v2')
    @admin = user(Profile::ADMIN)
    sign_in @admin
  end

  def user(profile, **attrs)
    User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                 password_confirmation: 'password123', profile_id: profile, **attrs)
  end

  test 'adiciona mais de uma conta, guarda segredos criptografados e não os mostra' do
    post client_tiny_accounts_path(@client), params: { tiny_account: { name: '03', cnpj: '11.222.333/0003-06', api_token: 'segredo-v2' } }
    assert_equal 2, @client.tiny_accounts.count
    account = @client.tiny_accounts.find_by!(cnpj: '11222333000306')
    assert_equal 'segredo-v2', account.api_token
    assert_not_includes account.ciphertext_for(:api_token), 'segredo-v2'

    [edit_client_path(@client), edit_client_tiny_account_path(@client, account)].each do |path|
      get path
      assert_response :success
      assert_not_includes response.body, 'segredo-v2'
    end
  end

  test 'segredo em branco mantém o atual' do
    patch client_tiny_account_path(@client, @account), params: { tiny_account: { name: 'Matriz', api_token: '' } }
    assert_equal %w[Matriz v2], @account.reload.values_at(:name, :api_token)
  end

  test 'quem não é admin não acessa' do
    sign_in user(Profile::USER, client: @client)
    get edit_client_tiny_account_path(@client, @account)
    assert_redirected_to crm_path
  end
end
