module Tiny
  # Ordens de compra da conta pela API v3: só leitura das atendidas (CustomAutomations::PurchaseTransferSync).
  class PurchaseOrders
    BASE = 'https://api.tiny.com.br/public-api/v3'.freeze
    FULFILLED = 1
    PAGE = 100

    class Error < StandardError; end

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

    private

    def get(path, query = {})
      response = HTTParty.get("#{BASE}#{path}", query:, timeout: 30, headers: { 'Authorization' => "Bearer #{token}" })
      raise Error, "O Tiny não devolveu as ordens de compra (HTTP #{response.code})" unless response.success? && response.parsed_response.is_a?(Hash)

      response.parsed_response
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, 'O Tiny não respondeu à leitura das ordens de compra'
    end

    def token = @token ||= Oauth.new(@account).access_token
  end
end
