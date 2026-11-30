require 'test_helper'

class CartRecoveryLinksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com",
                             site_url: 'https://loja.com.br')
    @checkout = @client.abandoned_checkouts.create!(
      shopify_checkout_id: SecureRandom.hex(6), checkout_created_at: Time.current,
      recovery_url: 'https://loja.com.br/123/checkouts/abc/recover?key=k'
    )
  end

  test 'com cupom passa pelo /discount da loja e segue para o checkout' do
    @checkout.update!(first_coupon_code: 'FARAH')

    get cart_recovery_link_path(slug: @checkout.slug)

    assert_redirected_to 'https://loja.com.br/discount/FARAH?redirect=%2F123%2Fcheckouts%2Fabc%2Frecover%3Fkey%3Dk'
  end

  test 'sem cupom vai direto para o checkout' do
    get cart_recovery_link_path(slug: @checkout.slug)

    assert_redirected_to 'https://loja.com.br/123/checkouts/abc/recover?key=k'
  end

  test 'checkout sem link vai para o site da loja' do
    @checkout.update!(recovery_url: nil)

    get cart_recovery_link_path(slug: @checkout.slug)

    assert_redirected_to 'https://loja.com.br'
  end

  test 'slug desconhecido vai para o endereço fixo do painel, não para o Host do pedido' do
    get cart_recovery_link_path(slug: 'naoexiste'), headers: { 'Host' => 'evil.example' }

    assert_redirected_to CartRecoveryLinksController::FALLBACK_URL
  end

  test 'registra os cliques, mas não conta HEAD' do
    get cart_recovery_link_path(slug: @checkout.slug)
    get cart_recovery_link_path(slug: @checkout.slug)
    head cart_recovery_link_path(slug: @checkout.slug)
    @checkout.reload

    assert_equal 2, @checkout.link_clicks
    assert @checkout.link_first_clicked_at <= @checkout.link_last_clicked_at
  end

  test 'link expirado vai para o site da loja e não registra clique' do
    @checkout.update!(checkout_created_at: 20.days.ago, first_notified_at: 16.days.ago)

    get cart_recovery_link_path(slug: @checkout.slug)

    assert_redirected_to 'https://loja.com.br'
    assert_equal 0, @checkout.reload.link_clicks
  end

  test 'limita os acessos por IP' do
    CartRecoveryLinksController::RATE_LIMIT_STORE.clear
    30.times { get cart_recovery_link_path(slug: 'tentativa') }
    assert_response :redirect

    get cart_recovery_link_path(slug: 'tentativa')
    assert_response :too_many_requests
  ensure
    CartRecoveryLinksController::RATE_LIMIT_STORE.clear
  end

  test 'slugs novos são longos' do
    assert_equal 32, @checkout.slug.length
  end

  test 'no domínio de links da loja abre o checkout dela' do
    @client.update!(cart_link_domain: 'link.loja.com.br')

    get cart_recovery_link_path(slug: @checkout.slug), headers: { 'Host' => 'link.loja.com.br' }

    assert_redirected_to 'https://loja.com.br/123/checkouts/abc/recover?key=k'
  end

  test 'no domínio de links de uma loja, o checkout de outra loja vai para o site da dona do domínio' do
    other = Client.create!(name: 'Outra', email: "outra-#{SecureRandom.hex(4)}@example.com",
                           site_url: 'https://outra.com.br', cart_link_domain: 'link.outra.com.br')

    get cart_recovery_link_path(slug: @checkout.slug), headers: { 'Host' => 'link.outra.com.br' }

    assert_redirected_to other.site_url
    assert_equal 0, @checkout.reload.link_clicks
  end
end
