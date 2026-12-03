require 'test_helper'

class OrderConfirmationLinksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "l-#{SecureRandom.hex(4)}@example.com", site_url: 'https://loja.com.br',
                             shopify_shop_url: 'x.myshopify.com', shopify_access_token: 't')
    @delivery = @client.order_confirmation_deliveries.create!(
      channel: 'whatsapp', shopify_order_id: '9', order_number: '#9', confirmed_at: 1.hour.ago, scheduled_at: 1.hour.ago,
      status: 'sent', sent_at: 1.hour.ago
    )
  end

  def visit(slug = @delivery.slug, agent: 'Mozilla/5.0 (iPhone)', **opts)
    get order_confirmation_link_path(slug:), headers: { 'User-Agent' => agent }.merge(opts)
  end

  def subscribe_with(state: 'NOT_SUBSCRIBED', errors: [], email: 'ana@example.com')
    queries = []
    shopify = Object.new
    shopify.define_singleton_method(:query) do |q|
      queries << q
      next { 'customerEmailMarketingConsentUpdate' => { 'userErrors' => errors } } if q.include?('mutation')

      { 'order' => { 'customer' => { 'id' => 'gid://shopify/Customer/5', 'email' => email, 'emailMarketingConsent' => { 'marketingState' => state } } } }
    end
    Shopify::Client.stub(:new, ->(_c) { shopify }) { OrderConfirmations::SubscribeJob.perform_now(@delivery.id) }
    @delivery.reload
    queries
  end

  test 'leva ao site, conta os cliques e inscreve uma vez só' do
    assert_enqueued_jobs(1, only: OrderConfirmations::SubscribeJob) { 2.times { visit } }
    assert_redirected_to 'https://loja.com.br'
    assert_equal [2, 'pending'], @delivery.reload.values_at(:link_clicks, :newsletter_status)
  end

  test 'robô de prévia e link antigo não inscrevem' do
    visit(agent: 'facebookexternalhit/1.1')
    visit(agent: 'WhatsApp/2.23 A')
    @delivery.update!(sent_at: 61.days.ago)
    visit
    assert_redirected_to 'https://loja.com.br'
    assert_nil @delivery.reload.newsletter_status
  end

  test 'celular Cubot e navegador do WhatsApp contam como pessoa' do
    visit(agent: 'Mozilla/5.0 (Linux; Android 13; CUBOT P80) Chrome/120 WhatsApp')
    assert_equal 'pending', @delivery.reload.newsletter_status
  end

  test 'slug desconhecido vai para o endereço fixo' do
    visit('naoexiste', 'Host' => 'evil.example')
    assert_redirected_to CartRecoveryLinksController::FALLBACK_URL
  end

  test 'inscreve quem não era inscrita e desfaz o descadastro antigo, mas não o bounce' do
    old = EmailSuppression.unsubscribe!(@client, 'ana@example.com')
    old.update_columns(created_at: 1.day.ago)
    visit
    queries = subscribe_with

    assert_equal 2, queries.size
    assert_equal 'subscribed', @delivery.newsletter_status
    assert_not EmailSuppression.suppressed?(@client, 'ana@example.com')
  end

  test 'bounce continua na lista de recusa' do
    EmailSuppression.unsubscribe!(@client, 'ana@example.com', source: 'bounce').update_columns(created_at: 1.day.ago)
    visit
    subscribe_with
    assert EmailSuppression.suppressed?(@client, 'ana@example.com')
  end

  test 'já inscrita não altera nada na Shopify' do
    visit
    assert_equal 1, subscribe_with(state: 'SUBSCRIBED').size
    assert_equal 'already', @delivery.newsletter_status
  end

  test 'recusa da Shopify fica pendente com o motivo e entra na nova tentativa' do
    visit
    subscribe_with(errors: [{ 'message' => 'Sem permissão' }])
    assert_equal ['pending', 'Sem permissão'], @delivery.values_at(:newsletter_status, :newsletter_error)
    assert_enqueued_with(job: OrderConfirmations::SubscribeJob, args: [@delivery.id]) { OrderConfirmations::SubscribeJob.perform_now }
  end
end
