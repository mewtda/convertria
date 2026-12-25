require "test_helper"

class HealthTest < ActionDispatch::IntegrationTest
  def with_checks(result)
    original = HealthCheck.instance_method(:checks)
    HealthCheck.define_method(:checks) { result }
    yield
  ensure
    HealthCheck.define_method(:checks, original)
  end

  test "banco responde" do
    assert HealthCheck.new.checks[:database]
  end

  test "200 com tudo certo e 503 dizendo o que falhou" do
    with_checks(database: true) { get "/health" }
    assert_response :ok
    with_checks(database: false) { get "/health" }
    assert_response :service_unavailable
    assert_equal({ "status" => "fail", "checks" => { "database" => false } }, response.parsed_body)
  end
end
