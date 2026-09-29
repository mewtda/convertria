module BuscaFrete
  module Providers
    class Base
      TIMEOUT = 8
      NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED,
                        Errno::ECONNRESET, OpenSSL::SSL::SSLError, HTTParty::Error, Timeout::Error].freeze
      TEST_DESTINATION = '01310100'.freeze

      attr_reader :credential

      def initialize(credential)
        @credential = credential
      end

      def quote(origin_cep:, destination_cep:, package:)
        raise NotImplementedError
      end

      def test_connection(origin_cep:)
        package = PackageBuilder::Package.new(weight_kg: BigDecimal('0.5'), length_cm: 20, width_cm: 15,
                                              height_cm: 10, value: BigDecimal('100'))
        services = quote(origin_cep: origin_cep, destination_cep: TEST_DESTINATION, package: package)
        [true, "Conectado: #{services.size} serviço(s) retornado(s).", services]
      rescue Error => e
        [false, "Falhou: #{e.message}", []]
      end

      private

      def cred(key) = credential[key]

      def service(code:, carrier:, name:, price:, days:)
        Service.new(provider: credential.provider, code: code.to_s, carrier: carrier.to_s, name: name.to_s,
                    price: money(price), days: days.to_i)
      end

      def money(value) = BigDecimal(value.to_s).round(2)

      def request(method, url, headers: {}, body: nil, query: nil, basic_auth: nil)
        options = { headers: headers, timeout: TIMEOUT }
        options[:query] = query if query
        options[:body] = body.to_json if body
        options[:basic_auth] = basic_auth if basic_auth
        response = HTTParty.public_send(method, url, **options)
        unless response.success?
          raise Error.new("HTTP #{response.code}: #{response.body.to_s.first(200)}", http_status: response.code)
        end

        parsed = response.parsed_response
        parsed.is_a?(String) ? JSON.parse(parsed) : parsed
      rescue JSON::ParserError
        raise Error, 'resposta inválida do provedor'
      rescue *NETWORK_ERRORS => e
        raise Error, "#{e.class.name}: #{e.message}".first(200)
      end
    end
  end
end
