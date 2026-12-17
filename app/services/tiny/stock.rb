module Tiny
  # Estoque e cadastro da conta pela API v3, em páginas de 100 (CustomAutomations::StoreStockSync). O Tiny deixa 60
  # chamadas por minuto: espera um pouco entre as páginas e, se mesmo assim responder 429, espera o tempo que ele pede.
  class Stock
    BASE = 'https://api.tiny.com.br/public-api/v3'.freeze
    PAGE = 100
    MAX_PAGES = 200
    RATE_LIMIT_RETRIES = 3

    class Error < StandardError; end

    def initialize(account, throttle: 1.1)
      @account = account
      @throttle = throttle
    end

    # Todos os produtos com o saldo: [{ 'idProduto', 'sku', 'saldo', 'depositos' => [...] }], pais inclusive.
    def balances = each_page('/estoque')

    # Todo o cadastro: [{ 'id', 'sku', 'tipoVariacao' (P pai, V variação, N simples) }].
    def products = each_page('/produtos')

    private

    def each_page(path)
      items = []
      MAX_PAGES.times do
        page = Array(get(path, limit: PAGE, offset: items.size)['itens'])
        items.concat(page)
        break if page.size < PAGE
      end
      items
    end

    def get(path, query, attempt = 0)
      sleep(@throttle) if @throttle.positive?
      response = HTTParty.get("#{BASE}#{path}", query:, timeout: 60, headers: { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' })
      if response.code == 429 && attempt < RATE_LIMIT_RETRIES
        sleep(response.headers['x-ratelimit-reset'].to_i.clamp(1, 60))
        return get(path, query, attempt + 1)
      end
      raise Error, "O Tiny não devolveu #{path} (HTTP #{response.code})" unless response.success? && response.parsed_response.is_a?(Hash)

      response.parsed_response
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError
      raise Error, "O Tiny não respondeu à leitura de #{path}"
    end

    def token = @token ||= Oauth.new(@account).access_token
  end
end
