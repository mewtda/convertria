# Ponte da Admin API da Shopify para apps de fora do Convertria (ex.: o portal de assinaturas da Mushin).
# O app manda a consulta GraphQL; o Convertria executa com o token do app ConvertriaCRM da loja (que renova
# sozinho e sai dos IPs liberados) e devolve a resposta da Shopify como veio.
#
# Só passam as operações da lista OPERATIONS (uma operação por chamada, sem aliases nem fragments), e cada
# chamada fica registrada em ShopifyProxyCall. A rotina personalizada "mushrooms_portal" liga e desliga.
class ShopifyProxy
  class Blocked < StandardError; end

  KIND = 'mushrooms_portal'.freeze
  DEFAULT_VERSION = '2026-10'.freeze
  VERSION_FORMAT = /\A20\d{2}-(01|04|07|10)\z/
  TIMEOUT = 20

  OPERATIONS = {
    'customers' => 'Buscar cliente', 'customer' => 'Ler cliente', 'customerCreate' => 'Criar cliente',
    'tagsAdd' => 'Adicionar tags', 'tagsRemove' => 'Remover tags',
    'discountCodeBasicCreate' => 'Cupom de troca', 'discountCodeFreeShippingCreate' => 'Cupom de frete grátis',
    'discountCodeDeactivate' => 'Desativar cupom',
    'orders' => 'Consultar pedidos', 'order' => 'Ler pedido'
  }.freeze
  COUPON_OPERATIONS = %w[discountCodeBasicCreate discountCodeFreeShippingCreate discountCodeDeactivate].freeze

  def self.enabled?(client) = CustomAutomationSetting.for(client, KIND).enabled?(default: true)

  # Campo raiz da operação, ou Blocked se a consulta não for uma operação simples da lista.
  def self.operation_for(query)
    source = query.to_s.gsub(/#[^\n]*/, '').gsub(/"(?:\\.|[^"\\])*"/, '""')
    raise Blocked, 'Fragments não são aceitos.' if source.include?('...')

    roots = []
    depth = 0
    parens = 0
    operations = 0
    source.scan(/[A-Za-z_][A-Za-z0-9_]*|[{}():]/) do |token|
      case token
      when '{' then depth += 1
                    operations += 1 if depth == 1
      when '}' then depth -= 1
      when '(' then parens += 1
      when ')' then parens -= 1
      when ':' then raise Blocked, 'Aliases não são aceitos.' if depth == 1 && parens.zero?
      else roots << token if depth == 1 && parens.zero?
      end
    end
    raise Blocked, 'Mande uma operação por chamada.' if operations != 1 || roots.size != 1
    raise Blocked, "Operação não liberada: #{roots.first}." unless OPERATIONS.key?(roots.first)

    roots.first
  end

  def initialize(client, integration: nil)
    @client = client
    @integration = integration
  end

  # Devolve [status HTTP, corpo da Shopify].
  def call(query:, variables: {}, api_version: nil)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    operation = self.class.operation_for(query)
    raise Blocked, 'A ponte da Shopify está desligada para este cliente.' unless self.class.enabled?(@client)
    raise Blocked, 'A loja não está conectada ao Convertria.' unless @client.shopify_configured?

    version = api_version.to_s.match?(VERSION_FORMAT) ? api_version.to_s : DEFAULT_VERSION
    response = HTTParty.post("https://#{shop}/admin/api/#{version}/graphql.json",
                             body: { query:, variables: variables.to_h }.to_json, timeout: TIMEOUT,
                             headers: { 'X-Shopify-Access-Token' => @client.shopify_access_token.to_s, 'Content-Type' => 'application/json' })
    body = parse(response.body)
    log(operation, response.success? && body['errors'].blank? && user_errors(body, operation).empty? ? 'ok' : 'error',
        variables, error: error_text(response, body, operation), started:)
    [response.code, body]
  rescue Blocked => e
    log(operation || 'desconhecida', 'blocked', variables, error: e.message, started:)
    [403, { 'errors' => [{ 'message' => e.message }] }]
  rescue HTTParty::Error, SocketError, SystemCallError, Timeout::Error => e
    log(operation, 'error', variables, error: e.message, started:)
    [502, { 'errors' => [{ 'message' => "Shopify indisponível: #{e.message}" }] }]
  end

  private

  def shop = @client.shopify_shop_url.to_s.sub(%r{\Ahttps?://}, '').delete_suffix('/')

  def parse(raw)
    raw.present? ? JSON.parse(raw) : {}
  rescue JSON::ParserError
    { 'errors' => [{ 'message' => "Resposta inválida da Shopify: #{raw.to_s.first(200)}" }] }
  end

  def user_errors(body, operation) = Array(body.dig('data', operation, 'userErrors'))

  def error_text(response, body, operation)
    messages = Array(body['errors']).map { |e|
      e.is_a?(Hash) ? e['message'] : e
    } + user_errors(body, operation).map do |e|
      e['message']
    end
    messages << "HTTP #{response.code}" if messages.empty? && !response.success?
    messages.compact_blank.join('; ').presence
  end

  # Guarda só o que ajuda a conferir (código, título, valor), nunca a consulta inteira.
  def summary(operation, variables)
    vars = variables.to_h.deep_stringify_keys
    input = vars['d'] || vars['basicCodeDiscount'] || vars['freeShippingCodeDiscount'] || {}
    {
      'code' => input['code'], 'title' => input['title'],
      'amount' => input.dig('customerGets', 'value', 'discountAmount', 'amount'),
      'id' => (vars['id'] if operation == 'discountCodeDeactivate'),
      'query' => (vars['q'] if operation.in?(%w[customers orders]))
    }.compact
  end

  def log(operation, status, variables, error:, started:)
    return if operation.blank?

    ShopifyProxyCall.create!(client: @client, integration_user: @integration, operation:, status:,
                             summary: summary(operation, variables), error_message: error,
                             duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
  rescue StandardError => e
    Rails.logger.error("[ShopifyProxy] Falha ao registrar a chamada: #{e.message}")
  end
end
