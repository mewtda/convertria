module Tiny
  # Ordens de compra da conta pela API v3: as atendidas (leitura) e a criação (CustomAutomations::BranchOrder).
  class PurchaseOrders
    BASE = 'https://api.tiny.com.br/public-api/v3'.freeze
    FULFILLED = 1
    PAGE = 100

    class Error < StandardError; end
    # Sem resposta clara do Tiny: a ordem pode ter sido criada.
    class Unclear < Error; end

    def initialize(account)
      @account = account
    end

    def fulfilled(since:)
      orders = []
      loop do
        data = get('/ordem-compra', situacao: FULFILLED, dataInicial: since.iso8601, limit: PAGE, offset: orders.size)
        page = Array(data['itens'])
        orders.concat(page)
        break if page.size < PAGE
      end
      orders
    end

    def find(id) = get("/ordem-compra/#{Integer(id)}")

    # Cria a ordem de compra. Devolve { 'id', 'numeroPedido', ... }.
    def create(payload)
      response = HTTParty.post("#{BASE}/ordem-compra", body: payload.to_json, timeout: 60,
                                                       headers: { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' })
      body = response.parsed_response
      return body if response.success? && body.is_a?(Hash) && body['id']
      raise Unclear, "O Tiny respondeu HTTP #{response.code} ao criar a ordem de compra" if response.code >= 500 || response.success?

      raise Error, "O Tiny recusou a ordem de compra: #{error_detail(body) || "HTTP #{response.code}"}"
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Unclear, 'O Tiny não respondeu à criação da ordem de compra'
    end

    private

    def get(path, query = {})
      response = HTTParty.get("#{BASE}#{path}", query:, timeout: 30, headers: { 'Authorization' => "Bearer #{token}" })
      raise Error, "O Tiny não devolveu as ordens de compra (HTTP #{response.code})" unless response.success? && response.parsed_response.is_a?(Hash)

      response.parsed_response
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, 'O Tiny não respondeu à leitura das ordens de compra'
    end

    def error_detail(body)
      return unless body.is_a?(Hash)

      details = Array(body['detalhes']).map { |d| d.is_a?(Hash) ? [d['campo'], d['mensagem']].compact.join(': ') : d.to_s }
      [body['mensagem'], *details].compact_blank.join(' ').presence
    end

    def token = @token ||= Oauth.new(@account).access_token
  end
end
