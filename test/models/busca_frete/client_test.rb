require_relative '../../busca_frete_test_helper'

class BuscaFrete::ClientTest < ActiveSupport::TestCase
  test 'cria setting padrão ao criar' do
    client = bf_client
    assert client.setting.persisted?
    assert_equal 'all', client.setting.display_mode
  end

  test 'valida domínio myshopify' do
    client = BuscaFrete::Client.new(shop_domain: 'https://loja.com', status: 'active')
    assert_not client.valid?
    assert client.errors[:shop_domain].any?
  end

  test 'access_token é criptografado no banco' do
    client = bf_client(access_token: 'shpat_segredo')
    raw = BuscaFrete::Client.connection.select_value("SELECT access_token FROM busca_frete_clients WHERE id = #{client.id}")
    assert_not_includes raw, 'shpat_segredo'
    assert_equal 'shpat_segredo', client.reload.access_token
  end

  test 'percentual de uso e link do admin' do
    client = bf_client(shop_domain: 'minha-loja.myshopify.com', quota_limit: 5000, quotes_used: 4000)
    assert_in_delta 80.0, client.usage_percent
    assert_equal 'https://admin.shopify.com/store/minha-loja/apps/busca-frete', client.admin_app_url
  end

  test 'apagar cliente apaga tentativas e provedores das tentativas' do
    client = bf_client
    attempt = client.quote_attempts.create!(origin: 'product', destination_cep: '01310100', outcome: 'success')
    attempt.provider_results.create!(provider: 'frenet', ok: true)
    client.destroy!
    assert_equal 0, BuscaFrete::QuoteAttemptProvider.where(quote_attempt_id: attempt.id).count
  end
end
