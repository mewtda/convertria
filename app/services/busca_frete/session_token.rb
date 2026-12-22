module BuscaFrete
  # Session token (JWT) que o App Bridge envia em cada requisição do admin embutido.
  module SessionToken
    class Invalid < StandardError; end

    module_function

    def decode(token)
      # Com segredo vazio o JWT aceitaria um token forjado por qualquer pessoa.
      raise Invalid, 'app não configurado' if BuscaFrete.api_secret.blank? || BuscaFrete.api_key.blank?

      payload, = JWT.decode(token, BuscaFrete.api_secret, true,
                            algorithm: 'HS256', aud: BuscaFrete.api_key, verify_aud: true, leeway: 10)
      shop = URI.parse(payload['dest'].to_s).host.to_s
      raise Invalid, 'dest inválido' unless shop.match?(Client::SHOP_DOMAIN_FORMAT)

      { shop: shop, sub: payload['sub'] }
    rescue JWT::DecodeError, URI::InvalidURIError => e
      raise Invalid, e.message
    end
  end
end
