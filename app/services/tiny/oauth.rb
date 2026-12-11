module Tiny
  # OAuth da API v3 do Tiny. O access token dura 4h e o refresh token, 1 dia. Os erros nunca levam token nem segredo.
  class Oauth
    BASE = 'https://accounts.tiny.com.br/realms/tiny/protocol/openid-connect'.freeze
    INFO_URL = 'https://api.tiny.com.br/public-api/v3/info'.freeze
    ORDERS_URL = 'https://api.tiny.com.br/public-api/v3/ordem-compra?limit=1'.freeze
    EXPIRY_MARGIN = 5.minutes
    # O acesso recém-emitido pode levar uns segundos para valer.
    UNAUTHORIZED_RETRIES = 3
    RETRY_WAIT = Rails.env.test? ? 0 : 2

    class Error < StandardError; end
    # O Tiny recusou a autorização: só reconectando pela tela.
    class Rejected < Error; end

    def initialize(account)
      @account = account
    end

    def authorize_url(redirect_uri:, state:)
      "#{BASE}/auth?#{{ client_id: @account.app_client_id, redirect_uri:, scope: 'openid', response_type: 'code', state: }.to_query}"
    end

    # Só guarda a autorização se ela for da empresa cadastrada (o Tiny usa a empresa logada no navegador).
    def connect!(code:, redirect_uri:)
      tokens = request_tokens(grant_type: 'authorization_code', code:, redirect_uri:)
      cnpj = company_cnpj(tokens['access_token'])
      raise Error, "O Tiny autorizou a empresa de CNPJ #{cnpj}, e não a desta conta. Troque a empresa no Tiny e conecte de novo." if cnpj != @account.cnpj

      store(tokens, connected_at: Time.current)
    end

    def access_token
      @account.with_lock do
        refresh if @account.access_token.blank? || @account.access_token_expires_at.nil? || @account.access_token_expires_at <= Time.current
      end
      @account.access_token
    end

    # Renova mesmo com o access token válido, para o refresh token (1 dia) nunca vencer.
    def refresh!
      @account.with_lock { refresh }
    end

    private

    def refresh
      raise Rejected, 'Conta do Tiny não conectada' if @account.refresh_token.blank?

      store(request_tokens(grant_type: 'refresh_token', refresh_token: @account.refresh_token))
    end

    def store(tokens, **extra)
      @account.update!(access_token: tokens['access_token'], refresh_token: tokens['refresh_token'].presence || @account.refresh_token,
                       access_token_expires_at: tokens['expires_in'].to_i.seconds.from_now - EXPIRY_MARGIN,
                       connection_error: nil, **extra)
    end

    def request_tokens(**params)
      response = HTTParty.post("#{BASE}/token", timeout: 30,
                                                body: params.merge(client_id: @account.app_client_id, client_secret: @account.app_client_secret))
      data = response.parsed_response
      return data if response.success? && data.is_a?(Hash) && data['access_token'].present?

      message = "O Tiny recusou a autorização (HTTP #{response.code})"
      raise(response.code.to_i.between?(400, 403) ? Rejected : Error, message)
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, 'O Tiny não respondeu à autorização'
    end

    def company_cnpj(token)
      response = api_get(INFO_URL, token)
      UNAUTHORIZED_RETRIES.times do
        break unless response.code == 401

        sleep RETRY_WAIT
        response = api_get(INFO_URL, token)
      end
      raise Error, info_error(response, token) unless response.success?

      response.parsed_response['cpfCnpj'].to_s.gsub(/\D/, '')
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, 'O Tiny não respondeu à conferência do CNPJ'
    end

    def api_get(url, token) = HTTParty.get(url, timeout: 10, headers: { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' })

    # Diz se o Tiny recusa só os dados da empresa ou também as ordens de compra. Nunca leva o token.
    def info_error(response, token)
      data = response.parsed_response
      reason = data.is_a?(Hash) ? data['mensagem'].to_s.truncate(150).presence : nil
      orders = api_get(ORDERS_URL, token).code
      "Não deu para conferir o CNPJ no Tiny (HTTP #{response.code}#{": #{reason}" if reason}). Ordens de compra: HTTP #{orders}. " \
        "Diagnóstico: #{token_summary(token)}; www-authenticate=#{response.headers['www-authenticate'].to_s.truncate(120).presence || 'vazio'}."
    end

    # Só dados que não dão acesso: emissor, destino, escopo, validade, os papéis e o campo public do Tiny (dizem se o
    # aplicativo saiu sem permissões) e os nomes (não os valores) dos demais campos.
    def token_summary(token)
      claims, = JWT.decode(token, nil, false)
      "emissor=#{claims['iss']}, destino=#{Array(claims['aud']).join('+').presence || 'vazio'}, " \
        "mesmo aplicativo=#{claims['azp'] == @account.app_client_id ? 'sim' : 'não'}, escopo=#{claims['scope']}, " \
        "validade=#{claims['exp'].to_i - Time.current.to_i}s, roles=#{claim_value(claims['roles'])}, " \
        "public=#{claim_value(claims['public'])}, campos=#{claims.keys.sort.join(',')}".truncate(1500)
    rescue JWT::DecodeError
      'o acesso não é um JWT'
    end

    def claim_value(value)
      return 'ausente' if value.nil?
      return 'vazio' if value.respond_to?(:empty?) && value.empty?

      (value.is_a?(String) ? value : value.to_json).truncate(400)
    end
  end
end
