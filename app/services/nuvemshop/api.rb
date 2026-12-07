module Nuvemshop
  # API REST da Nuvemshop (https://api.nuvemshop.com.br/2025-03/{store_id}).
  # Cabeçalho Authorization: Bearer, User-Agent obrigatório (sem ele a API devolve 400) e
  # limite de 2 chamadas por segundo por loja: no 429 espera o tempo de x-rate-limit-reset.
  class Api
    BASE_URL = 'https://api.nuvemshop.com.br/2025-03'.freeze
    USER_AGENT = 'Mewtda CRM (https://www.mewtda.com.br)'.freeze
    PER_PAGE = 200
    MAX_TRIES = 5

    class Error < StandardError
      attr_reader :status

      def initialize(message, status: nil)
        super(message)
        @status = status
      end
    end

    def initialize(store_id:, access_token:)
      @store_id = store_id
      @access_token = access_token
    end

    def self.for(client)
      new(store_id: client.nuvemshop_store_id, access_token: client.nuvemshop_access_token)
    end

    def get(path, query = {})
      request(:get, path, query:)
    end

    def post(path, body)
      request(:post, path, body: body.to_json)
    end

    def delete(path)
      request(:delete, path)
    end

    # Percorre a lista pelo since_id (ordem crescente de id), sem o teto de 10 mil itens da
    # paginação por página. Entrega um lote por vez.
    def each_batch(path, query = {})
      since_id = nil
      loop do
        batch = get(path, query.merge(per_page: PER_PAGE, since_id:).compact)
        batch = [] unless batch.is_a?(Array)
        break if batch.empty?

        yield batch
        break if batch.size < PER_PAGE

        since_id = batch.map { |item| item['id'].to_i }.max
      end
    end

    private

    def request(method, path, query: nil, body: nil, tries: 0)
      response = HTTParty.send(
        method, "#{BASE_URL}/#{@store_id}/#{path.delete_prefix('/')}",
        query:, body:, headers:, timeout: 30
      )

      if response.code == 429 && tries < MAX_TRIES
        sleep(retry_delay(response))
        return request(method, path, query:, body:, tries: tries + 1)
      end

      # Lista sem resultados vem como 404 "Last page is 0".
      return [] if response.code == 404 && method == :get && response.body.to_s.include?('Last page')

      unless response.success?
        raise Error.new("Nuvemshop #{method.upcase} #{path}: #{response.code} #{response.body.to_s.truncate(300)}",
                        status: response.code)
      end

      parse(response)
    end

    # Mesmo cuidado do token: se a resposta vier sem content-type JSON, converte o corpo.
    def parse(response)
      parsed = response.parsed_response
      return parsed unless parsed.is_a?(String)

      parsed.strip.empty? ? nil : JSON.parse(parsed)
    rescue JSON::ParserError
      parsed
    end

    def retry_delay(response)
      reset_ms = response.headers['x-rate-limit-reset'].to_i
      reset_ms.positive? ? [reset_ms / 1000.0, 10].min : 1
    end

    def headers
      {
        'Authorization' => "Bearer #{@access_token}",
        'User-Agent' => USER_AGENT,
        'Content-Type' => 'application/json; charset=utf-8'
      }
    end
  end
end
