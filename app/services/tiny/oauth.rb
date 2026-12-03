module Tiny
  # OAuth da API v3 do Tiny. O access token dura 4h e o refresh token, 1 dia. Os erros nunca levam token nem segredo.
  class Oauth
    BASE = 'https://accounts.tiny.com.br/realms/tiny/protocol/openid-connect'.freeze
    INFO_URL = 'https://api.tiny.com.br/public-api/v3/info'.freeze
    EXPIRY_MARGIN = 5.minutes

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
      response = HTTParty.get(INFO_URL, timeout: 30, headers: { 'Authorization' => "Bearer #{token}" })
      raise Error, "Não deu para conferir o CNPJ no Tiny (HTTP #{response.code})" unless response.success?

      response.parsed_response['cpfCnpj'].to_s.gsub(/\D/, '')
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, 'O Tiny não respondeu à conferência do CNPJ'
    end
  end
end
