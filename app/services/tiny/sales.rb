module Tiny
  # Pedidos de venda e notas de uma conta pela API v3 (CustomAutomations::StoreOrder). O Tiny não tem exclusão de pedido
  # na API: o que dá é cancelar.
  class Sales
    BASE = 'https://api.tiny.com.br/public-api/v3'.freeze
    PAGE = 100
    MAX_PAGES = 50
    RATE_LIMIT_RETRIES = 3
    OPEN = 0
    INVOICED = 1
    CANCELLED = 2
    APPROVED = 3
    PREPARING = 4
    SHIPPED = 5
    NFE = 55
    NETWORK_ERRORS = [SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, HTTParty::Error, JSON::ParserError].freeze

    class Error < StandardError; end
    # Sem resposta clara: o que foi pedido pode ter sido feito.
    class Unclear < Error; end

    def initialize(account, throttle: 1.1)
      @account = account
      @throttle = throttle
    end

    def orders(since:, **filters) = each_page('/pedidos', dataInicial: since.iso8601, **filters)
    def order(id) = get("/pedidos/#{Integer(id)}")
    def create_order(payload) = request(:post, '/pedidos', payload)
    def set_situation(id, situation) = request(:put, "/pedidos/#{Integer(id)}/situacao", { situacao: situation })
    def generate_invoice(order_id) = request(:post, "/pedidos/#{Integer(order_id)}/gerar-nota-fiscal", { modelo: NFE })
    def invoice(id) = get("/notas/#{Integer(id)}")
    def emit_invoice(id) = request(:post, "/notas/#{Integer(id)}/emitir", { enviarEmail: true }, timeout: 120)
    def post_invoice_stock(id) = request(:post, "/notas/#{Integer(id)}/lancar-estoque")
    def contacts(cpf_cnpj) = Array(get('/contatos', cpfCnpj: cpf_cnpj)['itens'])
    def create_contact(payload) = request(:post, '/contatos', payload)
    def update_contact(id, payload) = request(:put, "/contatos/#{Integer(id)}", payload)
    def products_with_code(code) = Array(get('/produtos', codigo: code, situacao: 'A')['itens'])
    def balance(product_id) = get("/estoque/#{Integer(product_id)}")['saldo'].to_d
    def payment_methods = @payment_methods ||= each_page('/formas-recebimento', situacao: 1)

    private

    def each_page(path, **query)
      items = []
      MAX_PAGES.times do
        page = Array(get(path, **query, limit: PAGE, offset: items.size)['itens'])
        items.concat(page)
        return items if page.size < PAGE
      end
      raise Error, "O Tiny devolveu páginas demais de #{path}"
    end

    def get(path, **query)
      response = perform(:get, path, query:, timeout: 60)
      return response.parsed_response if response.success? && response.parsed_response.is_a?(Hash)
      raise Unclear, "O Tiny respondeu HTTP #{response.code} em #{path}" if response.code >= 500 || response.code == 429 || response.success?

      raise Error, "#{@account.name}: #{detail(response)} (#{path})"
    end

    def request(verb, path, payload = nil, timeout: 60)
      response = perform(verb, path, body: payload&.to_json, timeout:)
      raise Unclear, "O Tiny respondeu HTTP #{response.code} em #{path}" if response.code >= 500 || response.code == 429
      raise Error, "#{@account.name}: #{detail(response)} (#{path})" unless response.success?

      response.parsed_response.is_a?(Hash) ? response.parsed_response : {}
    end

    def perform(verb, path, attempt = 0, **options)
      sleep(@throttle) if @throttle.positive?
      response = HTTParty.public_send(verb, "#{BASE}#{path}", **options.compact,
                                      headers: { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json', 'Content-Type' => 'application/json' })
      if response.code == 429 && attempt < RATE_LIMIT_RETRIES
        sleep(response.headers['x-ratelimit-reset'].to_i.clamp(1, 60)) if @throttle.positive?
        return perform(verb, path, attempt + 1, **options)
      end
      response.parsed_response # JSON quebrado falha aqui, como falta de resposta
      response
    rescue *NETWORK_ERRORS
      raise Unclear, "O Tiny não respondeu em #{path}"
    end

    def detail(response)
      body = response.parsed_response
      return "HTTP #{response.code}" unless body.is_a?(Hash)

      details = Array(body['detalhes']).map { |d| d.is_a?(Hash) ? [d['campo'], d['mensagem']].compact.join(': ') : d.to_s }
      [body['mensagem'], *details].compact_blank.join(' ').presence || "HTTP #{response.code}"
    end

    def token = Oauth.new(@account).access_token
  end
end
