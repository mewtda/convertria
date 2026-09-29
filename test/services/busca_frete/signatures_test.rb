require_relative '../../busca_frete_test_helper'

class BuscaFrete::SignaturesTest < ActiveSupport::TestCase
  test 'proxy: assinatura válida e adulterada' do
    query = signed_proxy_query('loja.myshopify.com')
    assert BuscaFrete::ProxySignature.valid?(query)
    assert_not BuscaFrete::ProxySignature.valid?(query.merge('shop' => 'outra.myshopify.com'))
    assert_not BuscaFrete::ProxySignature.valid?(query.except('signature'))
  end

  test 'proxy: valores em array são unidos por vírgula' do
    params = { 'shop' => 'loja.myshopify.com', 'ids' => %w[1 2] }
    sig = OpenSSL::HMAC.hexdigest('SHA256', BuscaFrete.api_secret, 'ids=1,2shop=loja.myshopify.com')
    assert BuscaFrete::ProxySignature.valid?(params.merge('signature' => sig))
  end

  test 'webhook' do
    body = '{"id":1}'
    hmac = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', BuscaFrete.api_secret, body))
    assert BuscaFrete::WebhookSignature.valid?(body, hmac)
    assert_not BuscaFrete::WebhookSignature.valid?(body, 'errado')
    assert_not BuscaFrete::WebhookSignature.valid?(body, nil)
  end

  test 'session token válido devolve a loja' do
    claims = BuscaFrete::SessionToken.decode(session_token_for('loja.myshopify.com'))
    assert_equal 'loja.myshopify.com', claims[:shop]
  end

  test 'session token com aud errado ou expirado é inválido' do
    assert_raises(BuscaFrete::SessionToken::Invalid) do
      BuscaFrete::SessionToken.decode(session_token_for('loja.myshopify.com', aud: 'outro-app'))
    end
    assert_raises(BuscaFrete::SessionToken::Invalid) do
      BuscaFrete::SessionToken.decode(session_token_for('loja.myshopify.com', exp: 1.hour.ago.to_i))
    end
    assert_raises(BuscaFrete::SessionToken::Invalid) do
      BuscaFrete::SessionToken.decode(session_token_for('loja.myshopify.com', dest: 'https://evil.com'))
    end
  end
end
