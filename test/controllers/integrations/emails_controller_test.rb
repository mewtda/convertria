require 'test_helper'

class Integrations::EmailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Mushin', email: "mushin-#{SecureRandom.hex(4)}@example.com")
    @integration = IntegrationUser.create!(client: @client, name: 'Portal', slug: "portal-#{SecureRandom.hex(4)}",
                                           active: true)
    @payload = { email: { to: 'ana@example.com', subject: 'Seu código', html_body: '<p>123456</p>',
                          text_body: '123456' } }
  end

  def post_email(payload = @payload, token: @integration.api_secret)
    post '/integrations/emails', params: payload, as: :json, headers: { 'Authorization' => "Bearer #{token}" }
  end

  test 'sends through the client SES service and answers accepted' do
    calls = []
    service = Object.new
    service.define_singleton_method(:call) do |**args|
      calls << args
      true
    end

    Ses::SendEmailService.stub(:new, lambda { |client, shared:|
      assert_equal @client, client
      assert shared
      service
    }) { post_email }

    assert_response :accepted
    assert_equal [{ to: 'ana@example.com', subject: 'Seu código', html_body: '<p>123456</p>', text_body: '123456' }],
                 calls
  end

  test 'answers unprocessable when the service does not send' do
    service = Object.new
    service.define_singleton_method(:call) { |**| false }
    Ses::SendEmailService.stub(:new, ->(*, **) { service }) { post_email }

    assert_response :unprocessable_entity
  end

  test 'requires the mandatory fields' do
    post_email({ email: { to: 'ana@example.com' } })

    assert_response :unprocessable_entity
  end

  test 'rejects unknown or inactive tokens' do
    post_email(token: 'nope')
    assert_response :unauthorized

    @integration.update!(active: false)
    post_email
    assert_response :unauthorized
  end
end
