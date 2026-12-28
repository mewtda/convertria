module Shipping
  # Correios com contrato próprio. Usa o cliente da API do Busca Frete, com três diferenças:
  # os serviços são consultados ao mesmo tempo e com prazo total (o checkout da Shopify espera 10 segundos),
  # um serviço lento ou sem cobertura não derruba os outros, e o contrato e a DR vêm da própria autenticação.
  class Correios < BuscaFrete::Providers::Correios
    DEADLINE = 6
    Credential = Struct.new(:id, :values, keyword_init: true) do
      def [](key) = values[key.to_s]
      def provider = 'correios'
      def environment = 'production'
      def sandbox? = false
    end

    def self.for(setting)
      new(Credential.new(id: "frete-#{setting.id}",
                         values: { 'user' => setting.correios_user, 'access_code' => setting.correios_access_code,
                                   'postcard' => setting.correios_postcard, 'services' => setting.correios_services.join(',') }))
    end

    def quote(origin_cep:, destination_cep:, package:)
      deadline = now + DEADLINE
      auth = Thread.new { attempt { auth_headers } }
      headers = finish(auth, deadline)
      raise headers if headers.is_a?(StandardError)

      threads = service_codes.map { |code| Thread.new { attempt { quote_service(code, headers, origin_cep, destination_cep, package) } } }
      results = threads.map { |thread| finish(thread, deadline) }
      services, errors = results.partition { |r| r.is_a?(BuscaFrete::Providers::Service) }
      raise errors.first if services.empty?

      services.each { |s| s.name = ShippingSetting::SERVICES.fetch(s.code, s.name) }
    end

    private

    def attempt
      yield
    rescue BuscaFrete::Providers::Error => e
      e
    rescue StandardError => e
      BuscaFrete::Providers::Error.new("resposta inesperada dos Correios (#{e.class})")
    end

    def finish(thread, deadline)
      thread.join([deadline - now, 0].max) ? thread.value : BuscaFrete::Providers::Error.new('Correios demoraram demais')
    end

    def cred(key) = %w[contract dr].include?(key) ? session[key] : super

    def token = session['token']

    def session
      @session ||= begin
        fingerprint = Digest::SHA256.hexdigest([cred('user'), cred('access_code'), cred('postcard')].join('|'))
        BuscaFrete.cache.fetch("frete_correios:#{credential.id}:#{fingerprint}", expires_in: TOKEN_TTL) do
          data = request(:post, "#{host}/token/v1/autentica/cartaopostagem",
                         headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json' },
                         basic_auth: { username: cred('user').to_s, password: cred('access_code').to_s },
                         body: { numero: cred('postcard').to_s })
          raise BuscaFrete::Providers::Error, 'Correios não devolveu token' if data['token'].blank?

          { 'token' => data['token'], 'contract' => data.dig('cartaoPostagem', 'contrato').to_s, 'dr' => data.dig('cartaoPostagem', 'dr').to_s }
        end
      end
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
