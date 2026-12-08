module Shopify
  # Valida o session token (JWT HS256) que a App Bridge manda na tela embutida do app próprio de uma loja.
  # Cada loja tem o próprio app (Client ID/secret em Integrações → Shopify), então o token é conferido com o
  # secret do cliente cujo Client ID está no `aud`, e a loja do `dest` tem que ser a desse cliente.
  class SessionToken
    class Invalid < StandardError; end

    LEEWAY = 10 # segundos de folga no relógio

    def self.verify!(token) = new(token).verify!

    def initialize(token)
      @token = token.to_s
    end

    def verify!
      raise Invalid, 'token ausente' if @token.blank?

      unverified, = JWT.decode(@token, nil, false)
      client = ::Client.find_by(shopify_api_key: unverified['aud'].to_s.presence || '-')
      raise Invalid, 'app desconhecido' unless client&.shopify_api_secret.present?

      payload, = JWT.decode(@token, client.shopify_api_secret, true,
                            algorithm: 'HS256', leeway: LEEWAY, verify_iat: false, aud: client.shopify_api_key, verify_aud: true)
      shop = URI.parse(payload['dest'].to_s).host
      raise Invalid, 'loja diferente da do cliente' unless shop.present? && shop == client.shopify_shop_url.to_s.sub(%r{\Ahttps?://}, '').delete_suffix('/')

      [client, payload]
    rescue JWT::DecodeError, URI::InvalidURIError => e
      raise Invalid, e.message
    end
  end
end
