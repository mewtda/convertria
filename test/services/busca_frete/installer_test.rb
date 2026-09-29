require_relative '../../busca_frete_test_helper'

class BuscaFrete::InstallerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @shop = 'nova-loja.myshopify.com'
    @exchange = stub_request(:post, "https://#{@shop}/admin/oauth/access_token")
                .to_return(status: 200, body: { access_token: 'shpat_novo', scope: 'read_products,write_products', expires_in: 3600,
                                                refresh_token: 'shprt_novo', refresh_token_expires_in: 7_776_000 }.to_json,
                           headers: { 'Content-Type' => 'application/json' })
  end

  test 'primeira instalação troca o token e cria cliente pendente de plano' do
    client = nil
    assert_enqueued_with(job: BuscaFrete::AfterInstallJob) do
      client = BuscaFrete::Installer.ensure!(shop: @shop, id_token: 'jwt')
    end
    assert_equal 'shpat_novo', client.access_token
    assert_equal 'shprt_novo', client.refresh_token
    assert_in_delta 1.hour.from_now, client.access_token_expires_at, 5
    assert_in_delta 90.days.from_now, client.refresh_token_expires_at, 5
    assert_equal 'pending_plan', client.status
    assert_requested(:post, "https://#{@shop}/admin/oauth/access_token") do |req|
      body = JSON.parse(req.body)
      body['subject_token'] == 'jwt' && body['expiring'] == 1
    end
  end

  test 'cliente já instalado não troca token de novo' do
    bf_client(shop_domain: @shop)
    BuscaFrete::Installer.ensure!(shop: @shop, id_token: 'jwt')
    assert_not_requested @exchange
  end

  test 'reinstalação volta a pendente de plano' do
    bf_client(shop_domain: @shop, status: 'uninstalled', access_token: nil, plan_key: 'basico')
    client = BuscaFrete::Installer.ensure!(shop: @shop, id_token: 'jwt')
    assert_equal 'pending_plan', client.status
    assert_nil client.plan_key
  end

  test 'falha no token exchange levanta erro' do
    stub_request(:post, "https://#{@shop}/admin/oauth/access_token").to_return(status: 400, body: '{}')
    assert_raises(BuscaFrete::TokenExchange::Error) { BuscaFrete::Installer.ensure!(shop: @shop, id_token: 'jwt') }
  end
end
