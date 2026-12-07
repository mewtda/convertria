require 'test_helper'

class Webhooks::NuvemshopControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SECRET = 'segredo-de-teste'.freeze

  setup do
    @previous_secret = ENV['NUVEMSHOP_CLIENT_SECRET']
    ENV['NUVEMSHOP_CLIENT_SECRET'] = SECRET
    @client = Client.create!(name: 'Aylla Hook', email: "hook-#{SecureRandom.hex(4)}@example.com",
                             nuvemshop_store_id: '4242', nuvemshop_access_token: 'token')
  end

  teardown { ENV['NUVEMSHOP_CLIENT_SECRET'] = @previous_secret }

  def post_signed(path, payload, secret: SECRET)
    body = payload.to_json
    post path, params: body, headers: { 'Content-Type' => 'application/json',
                                        'x-linkedstore-hmac-sha256' => OpenSSL::HMAC.hexdigest('SHA256', secret, body) }
  end

  test 'rejects a webhook with a wrong signature' do
    post_signed '/webhooks/nuvemshop', { store_id: 4242, event: 'order/paid', id: 1 }, secret: 'outro'

    assert_response :unauthorized
    assert_no_enqueued_jobs
  end

  test 'queues the event for the store client' do
    assert_enqueued_with(job: Nuvemshop::WebhookJob, args: [@client.id, 'order/paid', '991']) do
      post_signed '/webhooks/nuvemshop', { store_id: 4242, event: 'order/paid', id: 991 }
    end
    assert_response :ok
  end

  test 'an unknown store is acknowledged without queueing' do
    post_signed '/webhooks/nuvemshop', { store_id: 1, event: 'order/paid', id: 991 }

    assert_response :ok
    assert_no_enqueued_jobs
  end

  test 'customers redact wipes the personal data of that customer' do
    customer = Customer.create!(client: @client, shopify_customer_id: 'nuvemshop-77', first_name: 'Ana',
                                email: 'ana@example.com', phone: '+5511900000000')

    post_signed '/webhooks/nuvemshop/customers_redact', { store_id: 4242, customer: { id: 77 } }

    assert_response :ok
    customer.reload
    assert_nil customer.email
    assert_nil customer.phone
    assert_nil customer.first_name
  end

  test 'store redact disconnects the store' do
    post_signed '/webhooks/nuvemshop/store_redact', { store_id: 4242 }

    assert_response :ok
    assert_not @client.reload.nuvemshop_configured?
  end
end
