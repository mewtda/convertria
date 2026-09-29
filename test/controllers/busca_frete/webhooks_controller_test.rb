require_relative '../../busca_frete_test_helper'

class BuscaFrete::WebhooksControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def deliver(topic, shop, body = '{}', hmac: nil)
    hmac ||= Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', BuscaFrete.api_secret, body))
    post '/busca_frete/app/webhooks', params: body,
         headers: { 'Content-Type' => 'application/json', 'X-Shopify-Topic' => topic,
                    'X-Shopify-Shop-Domain' => shop, 'X-Shopify-Hmac-Sha256' => hmac }
  end

  test 'desinstalação' do
    client = bf_client
    deliver('app/uninstalled', client.shop_domain)
    assert_response :ok
    client.reload
    assert_equal 'uninstalled', client.status
    assert_nil client.access_token
  end

  test 'assinatura atualizada agenda sync' do
    client = bf_client
    assert_enqueued_with(job: BuscaFrete::BillingSyncJob, args: [client.id]) do
      deliver('app_subscriptions/update', client.shop_domain)
    end
  end

  test 'shop/redact apaga tudo' do
    client = bf_client
    deliver('shop/redact', client.shop_domain)
    assert_not BuscaFrete::Client.exists?(client.id)
  end

  test 'customers/redact e data_request respondem 200' do
    deliver('customers/redact', 'x.myshopify.com')
    assert_response :ok
    deliver('customers/data_request', 'x.myshopify.com')
    assert_response :ok
  end

  test 'HMAC inválido' do
    deliver('app/uninstalled', 'x.myshopify.com', hmac: 'errado')
    assert_response :unauthorized
  end
end
