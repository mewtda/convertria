module Nuvemshop
  # Instalação do app "Mewtda CRM" (Portal de Parceiros da Nuvemshop) numa loja.
  # Um app só para todos os clientes: o App ID e o Client Secret ficam no ambiente
  # (NUVEMSHOP_APP_ID, NUVEMSHOP_CLIENT_SECRET), não no cadastro do cliente.
  module Oauth
    TOKEN_URL = 'https://www.tiendanube.com/apps/authorize/token'.freeze
    DEFAULT_APP_ID = '57123'.freeze

    class Error < StandardError; end

    module_function

    def app_id
      ENV.fetch('NUVEMSHOP_APP_ID', DEFAULT_APP_ID)
    end

    def client_secret
      ENV['NUVEMSHOP_CLIENT_SECRET'].presence || raise(Error, 'NUVEMSHOP_CLIENT_SECRET não configurado.')
    end

    def configured?
      ENV['NUVEMSHOP_CLIENT_SECRET'].present?
    end

    # Tela de autorização dentro do painel da própria loja; a Nuvemshop devolve o state no retorno.
    def authorize_url(store_host, state:)
      "https://#{store_host}/admin/apps/#{app_id}/authorize?#{{ state: }.to_query}"
    end

    # Troca o código (vale 5 minutos) pelo token. Devolve { store_id:, access_token:, scope: }.
    def exchange(code)
      response = HTTParty.post(
        TOKEN_URL,
        body: { client_id: app_id, client_secret:, grant_type: 'authorization_code', code: }.to_json,
        headers: { 'Content-Type' => 'application/json' },
        timeout: 30
      )
      data = parse_json(response.body)
      token = data['access_token']
      store_id = (data['user_id'] || data['store_id']).to_s

      if token.blank? || store_id.blank?
        reason = data['error_description'] || data['error'] || "HTTP #{response.code}"
        raise Error, "A Nuvemshop recusou a conexão: #{reason}"
      end

      { store_id:, access_token: token, scope: data['scope'] }
    end

    # O endpoint de token responde JSON com content-type text/html: o HTTParty não converte sozinho.
    def parse_json(body)
      parsed = JSON.parse(body.to_s)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end

    # Assinatura dos webhooks: HMAC-SHA256 (hex) do corpo cru com o Client Secret do app.
    def valid_webhook?(raw_body, signature)
      return false if signature.blank? || !configured?

      expected = OpenSSL::HMAC.hexdigest('SHA256', client_secret, raw_body)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
    end
  end
end
