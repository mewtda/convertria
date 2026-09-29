module BuscaFrete
  module Providers
    # API CWS: https://www.correios.com.br/atendimento/developers
    class Correios < Base
      DEFAULT_SERVICES = %w[03220 03298].freeze
      SERVICE_NAMES = {
        '03220' => 'SEDEX', '03298' => 'PAC', '04162' => 'SEDEX', '04669' => 'PAC',
        '03158' => 'SEDEX 10', '04227' => 'Mini Envios'
      }.freeze
      TOKEN_TTL = 50.minutes

      # Um serviço fora do contrato não derruba os outros; só falha se todos falharem.
      def quote(origin_cep:, destination_cep:, package:)
        headers = auth_headers
        errors = []
        services = service_codes.filter_map do |code|
          quote_service(code, headers, origin_cep, destination_cep, package)
        rescue Error => e
          errors << e
          nil
        end
        raise errors.first if services.empty? && errors.any?

        services
      end

      private

      def quote_service(code, headers, origin_cep, destination_cep, package)
        price = request(:get, "#{host}/preco/v1/nacional/#{code}", headers: headers,
                                                                  query: price_query(origin_cep, destination_cep, package))
        term = request(:get, "#{host}/prazo/v1/nacional/#{code}", headers: headers,
                                                                 query: { cepOrigem: origin_cep, cepDestino: destination_cep })
        service(code: code, carrier: 'Correios', name: SERVICE_NAMES.fetch(code, "Correios #{code}"),
                price: parse_price(price['pcFinal']), days: term['prazoEntrega'])
      end

      def host = credential.sandbox? ? 'https://apihom.correios.com.br' : 'https://api.correios.com.br'

      def service_codes
        codes = cred('services').to_s.split(/[,\s]+/).select { _1.match?(/\A\d{5}\z/) }
        codes.presence || DEFAULT_SERVICES
      end

      def price_query(origin_cep, destination_cep, package)
        { cepOrigem: origin_cep, cepDestino: destination_cep, psObjeto: (package.weight_kg * 1000).ceil,
          tpObjeto: 2, comprimento: package.length_cm, largura: package.width_cm, altura: package.height_cm,
          nuContrato: cred('contract').presence, nuDR: cred('dr').presence }.compact
      end

      def auth_headers = { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' }

      def token
        fingerprint = Digest::SHA256.hexdigest([cred('user'), cred('access_code'), cred('postcard'), credential.environment].join('|'))
        BuscaFrete.cache.fetch("correios_token:#{credential.id}:#{fingerprint}", expires_in: TOKEN_TTL) do
          data = request(:post, "#{host}/token/v1/autentica/cartaopostagem",
                         headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' },
                         basic_auth: { username: cred('user').to_s, password: cred('access_code').to_s },
                         body: { numero: cred('postcard').to_s })
          data['token'].presence || raise(Error, 'Correios não devolveu token')
        end
      end

      # "1.234,56" ou "25.40"
      def parse_price(value)
        str = value.to_s
        str = str.delete('.').tr(',', '.') if str.include?(',')
        str
      end
    end
  end
end
