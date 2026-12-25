require 'test_helper'

class ShopifyEventsRecordingTest < ActionDispatch::IntegrationTest
  setup do
    @saved = ENV.fetch('SHOPIFY_EVENTS_ENABLED', nil)
    client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    @integration = IntegrationUser.create!(name: 'Pixel', slug: "pixel-#{SecureRandom.hex(4)}", api_secret: SecureRandom.hex(8), client: client)
  end

  teardown { ENV['SHOPIFY_EVENTS_ENABLED'] = @saved }

  def send_event
    post '/integrations/shopify/events', params: { name: 'page_viewed', session_id: 's1' }.to_json,
                                         headers: { 'Authorization' => "Bearer #{@integration.api_secret}", 'Content-Type' => 'application/json' }
  end

  test 'desligado, responde ok ao pixel sem gravar; ligado, grava' do
    ENV['SHOPIFY_EVENTS_ENABLED'] = nil
    assert_no_difference('ShopifyEvent.count') { send_event }
    assert_response :ok

    ENV['SHOPIFY_EVENTS_ENABLED'] = 'true'
    assert_difference('ShopifyEvent.count') { send_event }
  end
end
