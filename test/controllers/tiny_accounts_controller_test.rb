require 'test_helper'
require 'minitest/mock'

class TinyAccountsControllerTest < ActionDispatch::IntegrationTest
  Response = Struct.new(:code, :parsed_response) do
    def success? = code == 200
    def headers = {}
  end

  setup do
    Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'Loja', email: "l-#{SecureRandom.hex(4)}@example.com")
    @account = @client.tiny_accounts.create!(name: '01', cnpj: '11.222.333/0001-44', api_token: 'v2', app_client_id: 'app', app_client_secret: 'seg')
    @admin = user(Profile::ADMIN)
    sign_in @admin
  end

  def user(profile, **attrs)
    User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                 password_confirmation: 'password123', profile_id: profile, **attrs)
  end

  def tokens(**extra) = Response.new(200, { 'access_token' => 'a1', 'refresh_token' => 'r1', 'expires_in' => 14_400 }.merge(extra.stringify_keys))

  def authorize(cnpj: '11222333000144')
    post connect_client_tiny_account_path(@client, @account)
    state = Rack::Utils.parse_query(URI(response.location).query)['state']
    HTTParty.stub(:post, tokens) do
      HTTParty.stub(:get, Response.new(200, { 'cpfCnpj' => cnpj })) { get tiny_callback_path(code: 'c', state:) }
    end
    @account.reload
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
    patch client_tiny_account_path(@client, @account), params: { tiny_account: { name: 'Matriz', api_token: '', app_client_secret: '' } }
    assert_equal %w[Matriz v2 seg], @account.reload.values_at(:name, :api_token, :app_client_secret)
  end

  test 'conecta e guarda os tokens quando o CNPJ confere' do
    authorize
    assert @account.connected?
    assert_equal %w[a1 r1], @account.values_at(:access_token, :refresh_token)
  end

  test 'recusa a autorização de outra empresa' do
    authorize(cnpj: '11222333000306')
    assert_nil @account.refresh_token
    assert_match 'Troque a empresa', flash[:alert]
  end

  def connect_with(get)
    post connect_client_tiny_account_path(@client, @account)
    state = Rack::Utils.parse_query(URI(response.location).query)['state']
    HTTParty.stub(:post, tokens) { HTTParty.stub(:get, get) { get tiny_callback_path(code: 'c', state:) } }
    @account.reload
  end

  test 'acesso que demora a valer é tentado de novo' do
    replies = [Response.new(401, nil), Response.new(200, { 'cpfCnpj' => '11222333000144' })]
    connect_with(->(*) { replies.shift })
    assert @account.connected?
  end

  test '401 persistente mostra o motivo e o que o Tiny libera, sem conectar' do
    connect_with(->(url, **) { url.include?('/info') ? Response.new(401, { 'mensagem' => 'sem acesso' }) : Response.new(200, {}) })
    assert_nil @account.refresh_token
    assert_match 'HTTP 401: sem acesso', flash[:alert]
    assert_match 'Ordens de compra: HTTP 200', flash[:alert]
  end

  test 'diagnóstico do 401 não mostra o token nem os dados pessoais dele' do
    jwt = JWT.encode({ 'iss' => 'tiny', 'azp' => 'app', 'exp' => 1.hour.from_now.to_i, 'email' => 'dona@loja.com' }, 'x', 'HS256')
    post connect_client_tiny_account_path(@client, @account)
    state = Rack::Utils.parse_query(URI(response.location).query)['state']
    HTTParty.stub(:post, tokens(access_token: jwt)) { HTTParty.stub(:get, Response.new(401, nil)) { get tiny_callback_path(code: 'c', state:) } }
    assert_match 'mesmo aplicativo=sim', flash[:alert]
    [jwt, 'dona@loja.com'].each { |secret| assert_not_includes flash[:alert], secret }
  end

  test 'callback com state inválido ou de outro usuário não conecta' do
    get tiny_callback_path(code: 'c', state: 'x')
    assert_redirected_to clients_path

    post connect_client_tiny_account_path(@client, @account)
    state = Rack::Utils.parse_query(URI(response.location).query)['state']
    sign_in user(Profile::ADMIN)
    get tiny_callback_path(code: 'c', state:)
    assert_redirected_to clients_path
    assert_nil @account.reload.refresh_token
  end

  test 'trocar o aplicativo desfaz a conexão' do
    authorize
    @account.update!(app_client_id: 'outro')
    assert_nil @account.reload.refresh_token
  end

  test 'job renova os tokens; recusa pede reconexão e falha passageira não' do
    authorize
    HTTParty.stub(:post, tokens(access_token: 'a2', refresh_token: 'r2')) { Tiny::RefreshTokensJob.perform_now }
    assert_equal %w[a2 r2], @account.reload.values_at(:access_token, :refresh_token)

    HTTParty.stub(:post, Response.new(503, nil)) { Tiny::RefreshTokensJob.perform_now }
    assert @account.reload.connected?

    HTTParty.stub(:post, Response.new(400, {})) { Tiny::RefreshTokensJob.perform_now }
    assert_match 'Reconecte', @account.reload.connection_error
  end

  test 'quem não é admin não acessa' do
    sign_in user(Profile::USER, client: @client)
    get edit_client_tiny_account_path(@client, @account)
    assert_redirected_to crm_path
    post connect_client_tiny_account_path(@client, @account)
    assert_redirected_to crm_path
  end
end
