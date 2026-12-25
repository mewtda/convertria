require 'test_helper'

class BuscaFreteDisabledTest < ActionDispatch::IntegrationTest
  def with_flag(value)
    previous = ENV['BUSCA_FRETE_ENABLED']
    ENV['BUSCA_FRETE_ENABLED'] = value
    Rails.application.reload_routes!
    yield
  ensure
    ENV['BUSCA_FRETE_ENABLED'] = previous
    Rails.application.reload_routes!
  end

  test 'without the flag the app has no routes' do
    with_flag(nil) do
      assert_not BuscaFrete.enabled?
      assert_empty(Rails.application.routes.routes.select { |route| route.path.spec.to_s.include?('busca_frete') })
    end
  end

  test 'without the flag the admin menu does not break nor show it' do
    with_flag(nil) do
      profile = Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
      sign_in User.create!(name: 'A', email: "a-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                           password_confirmation: 'password123', profile:)
      get users_path
      assert_response :success
      assert_no_match 'Busca Frete', response.body
    end
  end

  test 'without the flag its scheduled jobs are left out' do
    jobs = YAML.load_file(Rails.root.join('config/schedule.yml'))
    with_flag(nil) { assert_empty BuscaFrete.active_schedule(jobs).keys.grep(/busca_frete/) }
    with_flag('true') { assert_equal jobs, BuscaFrete.active_schedule(jobs) }
  end
end
