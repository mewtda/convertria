require 'test_helper'

class BuscaFrete::SessionTokenUnconfiguredTest < ActiveSupport::TestCase
  test 'sem segredo configurado recusa token assinado com segredo vazio' do
    payload = { dest: 'https://loja.myshopify.com', aud: BuscaFrete.api_key, exp: 1.minute.from_now.to_i }
    head = [{ alg: 'HS256' }, payload].map { |part| Base64.urlsafe_encode64(part.to_json, padding: false) }.join('.')
    forged = "#{head}.#{Base64.urlsafe_encode64(OpenSSL::HMAC.digest('SHA256', '', head), padding: false)}"

    BuscaFrete.stub(:api_secret, '') do
      assert_raises(BuscaFrete::SessionToken::Invalid) { BuscaFrete::SessionToken.decode(forged) }
    end
  end
end
