require 'test_helper'

class NuvemshopAuthControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @previous_secret = ENV['NUVEMSHOP_CLIENT_SECRET']
    ENV['NUVEMSHOP_CLIENT_SECRET'] = 'segredo'
    Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
    @admin = User.create!(name: 'Admin', email: "admin-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                          password_confirmation: 'password123', profile_id: Profile::ADMIN)
    @client = Client.create!(name: 'Aylla Auth', email: "auth-#{SecureRandom.hex(4)}@example.com",
                             nuvemshop_store_url: 'https://shopaylla2.lojavirtualnuvem.com.br/admin')
  end

  teardown { ENV['NUVEMSHOP_CLIENT_SECRET'] = @previous_secret }

  test 'stores the store url as a bare host' do
    assert_equal 'shopaylla2.lojavirtualnuvem.com.br', @client.nuvemshop_store_url
  end

  test 'connect sends the admin to the store authorization page with a signed state' do
    sign_in @admin

    get client_nuvemshop_auth_path(@client)

    assert_response :redirect
    assert_match %r{\Ahttps://shopaylla2\.lojavirtualnuvem\.com\.br/admin/apps/57123/authorize\?state=}, response.location
  end

  test 'callback with a valid state saves the token and queues the first full sync' do
    sign_in @admin
    get client_nuvemshop_auth_path(@client)
    state = Rack::Utils.parse_query(URI(response.location).query)['state']

    Nuvemshop::Oauth.stub(:exchange, { store_id: '987654', access_token: 'tok', scope: 'read_orders' }) do
      assert_enqueued_with(job: Nuvemshop::SyncJob) do
        get nuvemshop_callback_path(code: 'abc', state:)
      end
    end

    assert_redirected_to store_integration_path('nuvemshop', client_id: @client.id)
    @client.reload
    assert_equal '987654', @client.nuvemshop_store_id
    assert_equal 'tok', @client.nuvemshop_access_token
    job = enqueued_jobs.find { |j| j['job_class'] == 'Nuvemshop::SyncJob' }
    assert_includes job['arguments'].to_s, 'https://www.example.com/webhooks/nuvemshop'
  end

  test 'callback without state finds the client by the store domain' do
    store = { 'original_domain' => 'shopaylla2.lojavirtualnuvem.com.br', 'domains' => ['www.aylla.com.br'] }
    fake_api = Object.new
    fake_api.define_singleton_method(:get) { |_path| store }

    Nuvemshop::Oauth.stub(:exchange, { store_id: '111', access_token: 'tok2', scope: '' }) do
      Nuvemshop::Api.stub(:new, fake_api) do
        get nuvemshop_callback_path(code: 'abc')
      end
    end

    assert_redirected_to store_integration_path('nuvemshop', client_id: @client.id)
    assert_equal '111', @client.reload.nuvemshop_store_id
  end

  test 'callback for a store that is not registered explains what to do' do
    fake_api = Object.new
    fake_api.define_singleton_method(:get) { |_path| { 'original_domain' => 'outra.lojavirtualnuvem.com.br' } }

    Nuvemshop::Oauth.stub(:exchange, { store_id: '222', access_token: 'tok3', scope: '' }) do
      Nuvemshop::Api.stub(:new, fake_api) { get nuvemshop_callback_path(code: 'abc') }
    end

    assert_response :unprocessable_entity
    assert_match 'não está cadastrada', response.body
  end
end
