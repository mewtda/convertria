module CustomAutomations
  # Cliente mínimo da API v2 do Tiny (https://tiny.com.br/api-docs/api2), uma
  # instância por token/conta. Respeita o limite de requisições do Tiny: espera
  # um pouco entre chamadas e, se a API responder "bloqueada" (código 6), dá um
  # tempo e tenta de novo antes de desistir.
  class TinyApi
    BASE_URL = 'https://api.tiny.com.br/api2'.freeze
    NO_RECORDS = '20'.freeze
    RATE_LIMITED = '6'.freeze
    MAX_RATE_LIMIT_RETRIES = 3
    INVOICE_TIMEOUT = 600

    class Error < StandardError; end
    # Resposta ilegível: o Tiny pode ter feito o que foi pedido.
    class UnclearResponse < Error; end

    def initialize(token, throttle: 1.0, rate_limit_wait: 60)
      raise ArgumentError, 'Token do Tiny não configurado' if token.blank?

      @token = token
      @throttle = throttle
      @rate_limit_wait = rate_limit_wait
    end

    # Dados da empresa dona da conta (razão social, CNPJ, IE, endereço).
    def account_info
      call('info.php')['conta']
    end

    # Procura um produto pelo código (SKU) exato — a pesquisa do Tiny é por
    # "contém", então filtra o resultado pelo código idêntico. Ignora produtos
    # pai (tipoVariacao "P"): eles não podem ir numa nota, e na matriz da
    # Fernanda Farah há pais com o mesmo código de variações reais.
    def find_product_by_code(code)
      match = products_with_code(code).find { |p| p['tipoVariacao'] != 'P' }
      match && product(match['id'])
    end

    # Todos os produtos com este código exato, pais (tipoVariacao "P") inclusive, como a pesquisa devolve.
    def products_with_code(code)
      result = call('produtos.pesquisa.php', pesquisa: code, allow_empty: true)
      Array(result['produtos']).map { |p| p['produto'] }.select { |p| p['codigo'].to_s == code.to_s }
    end

    def product(id)
      call('produto.obter.php', id: id)['produto']
    end

    # Produtos (pais, variações e simples) que o Tiny acha pela pesquisa ("contém", no nome ou no código) ou pelo GTIN.
    def search_products(term = nil, gtin: nil)
      params = gtin ? { pesquisa: '', gtin: } : { pesquisa: term }
      Array(call('produtos.pesquisa.php', allow_empty: true, **params)['produtos']).map { |p| p['produto'] }
    end

    # Cadastra um produto simples. Devolve o id.
    def create_product(attributes)
      payload = { 'produtos' => [{ 'produto' => { 'sequencia' => '1', 'situacao' => 'A', 'tipo' => 'P', 'classe_produto' => 'S' }.merge(attributes) }] }
      result = call('produto.incluir.php', produto: payload.to_json)
      registro = records(result).first || {}
      raise Error, format_errors(registro['erros']) if registro['status'] != 'OK'

      registro['id'].to_s
    end

    # Uma página (100) dos pedidos de venda feitos a partir de `since` para o cliente deste CNPJ. Retorna [pedidos, numero_paginas].
    def sales_orders_page(cpf_cnpj, since, page)
      result = call('pedidos.pesquisa.php', allow_empty: true, cpf_cnpj:, dataInicial: since.strftime('%d/%m/%Y'), pagina: page)
      [Array(result['pedidos']).map { |p| p['pedido'] }, result['numero_paginas'].to_i]
    end

    def sales_order(id)
      call('pedido.obter.php', id:)['pedido']
    end

    # Contato (cliente/fornecedor) com este CPF/CNPJ. Devolve o id ou nil.
    def find_contact_id(cpf_cnpj)
      result = call('contatos.pesquisa.php', allow_empty: true, pesquisa: '', cpf_cnpj:)
      Array(result['contatos']).map { |c| c['contato'] }.find { |c| c['cpf_cnpj'].to_s.gsub(/\D/, '') == cpf_cnpj }&.dig('id')&.to_s
    end

    def invoice(id)
      call('nota.fiscal.obter.php', id:)['nota_fiscal']
    end

    # Nota de entrada já incluída com este número e série, vinda deste CNPJ. Devolve o id ou nil.
    def find_entry_invoice(number:, series:, issuer_cnpj:)
      result = call('notas.fiscais.pesquisa.php', allow_empty: true, numero: number.to_i.to_s)
      Array(result['notas_fiscais']).map { |n| n['nota_fiscal'] || n }.find do |n|
        n['tipo'] == 'E' && n['serie'].to_s == series.to_s && n['numero'].to_i == number.to_i &&
          n.dig('cliente', 'cpf_cnpj').to_s.gsub(/\D/, '') == issuer_cnpj
      end&.dig('id')&.to_s
    end

    # Uma página (100) das notas de saída emitidas desde `since`. Retorna [notas, numero_paginas].
    # Os nomes que valem são dataInicial e tipoNota: com data_inicial (o da documentação nova) o Tiny devolve o histórico inteiro.
    def outgoing_invoices_page(since, page)
      result = call('notas.fiscais.pesquisa.php', allow_empty: true, tipoNota: 'S', dataInicial: since.strftime('%d/%m/%Y'), pagina: page)
      [Array(result['notas_fiscais'] || result['notas']).map { |n| n['nota_fiscal'] || n }, result['numero_paginas'].to_i]
    end

    # Inclui a nota sem emitir — fica como "pendente" no Tiny até chamar emit_invoice.
    def create_invoice(payload)
      # Nota com centenas de itens: o Tiny leva bem mais de 60s pra responder e,
      # se a gente desistir antes, ele cria a nota mesmo assim (fica órfã).
      result = call('nota.fiscal.incluir.php', timeout: INVOICE_TIMEOUT, nota: payload.to_json)
      registro = records(result).first || {}
      raise Error, format_errors(registro['erros']) if registro['status'] != 'OK'

      registro
    end

    def emit_invoice(id)
      call('nota.fiscal.emitir.php', id: id, enviarEmail: 'N')
    end

    # XML da nota, como a SEFAZ autorizou. Este endpoint responde em XML, com a nota dentro de <xml_nfe>.
    def invoice_xml(id)
      sleep(@throttle) if @throttle.positive?
      response = HTTParty.post("#{BASE_URL}/nota.fiscal.obter.xml.php", body: { token: @token, formato: 'json', id: }, timeout: 60, format: :plain)
      xml = response.body.to_s.dup.force_encoding('UTF-8')
      xml[%r{<nfeProc.*</nfeProc>}m] || raise(Error, 'O Tiny ainda não tem o XML autorizado desta nota.')
    rescue Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError
      raise Error, 'O Tiny não respondeu ao pedido do XML. Tente de novo.'
    end

    # Lança o estoque da nota no depósito padrão da conta.
    def post_invoice_stock(id)
      call('nota.fiscal.lancar.estoque.php', timeout: INVOICE_TIMEOUT, id:)
    end

    def stock(id)
      call('produto.obter.estoque.php', id:)['produto']
    end

    # Uma página (100 itens) do cadastro inteiro: pais (P), variações (V) e simples (N).
    # Retorna [produtos, numero_paginas].
    def products_page(page)
      result = call('produtos.pesquisa.php', pesquisa: '', pagina: page, allow_empty: true)
      [Array(result['produtos']).map { |p| p['produto'] }, result['numero_paginas'].to_i]
    end

    # Produtos com estoque alterado desde `since` (o Tiny só guarda ~30 dias), com o saldo
    # de cada depósito. Retorna [produtos, numero_paginas].
    def stock_changes_page(since, page)
      result = call('lista.atualizacoes.estoque.php', allow_empty: true, pagina: page,
                                                      dataAlteracao: since.strftime('%d/%m/%Y %H:%M:%S'))
      [Array(result['produtos']).map { |p| p['produto'] }, result['numero_paginas'].to_i]
    end

    # Balanço: deixa o depósito com exatamente `quantity` (não soma nem subtrai).
    def set_stock(id, quantity, deposit:, note: nil)
      payload = { estoque: { idProduto: id.to_s, tipo: 'B', quantidade: quantity.to_s, deposito: deposit,
                             observacoes: note }.compact }
      result = call('produto.atualizar.estoque.php', estoque: payload.to_json)
      registro = records(result).first || {}
      raise Error, format_errors(registro['erros']) if registro['status'] && registro['status'] != 'OK'

      registro
    end

    private

    def call(endpoint, allow_empty: false, timeout: 60, **params)
      attempts = 0

      loop do
        sleep(@throttle) if @throttle.positive?
        response = HTTParty.post("#{BASE_URL}/#{endpoint}",
                                 body: params.merge(token: @token, formato: 'json'),
                                 timeout: timeout)
        retorno = begin
          JSON.parse(response.body)['retorno'] || {}
        rescue JSON::ParserError
          raise UnclearResponse, "Tiny #{endpoint}: resposta inválida (#{response.code}: #{response.body.to_s.squish.first(150)})"
        end

        return retorno if retorno['status'] == 'OK'
        return {} if allow_empty && retorno['codigo_erro'].to_s == NO_RECORDS

        if retorno['codigo_erro'].to_s == RATE_LIMITED && attempts < MAX_RATE_LIMIT_RETRIES
          attempts += 1
          sleep(@rate_limit_wait)
          next
        end

        # Na inclusão de nota os erros de validação vêm dentro de cada registro.
        record_errors = records(retorno).flat_map { |r| Array(r['erros']) }
        raise Error, "Tiny #{endpoint}: #{format_errors(Array(retorno['erros']) + record_errors)}"
      end
    end

    # Com um registro só, o Tiny devolve "registros" como objeto
    # ({"registro" => {...}}), e não como lista ([{"registro" => {...}}]).
    def records(retorno)
      registros = retorno['registros']
      registros = [registros] if registros.is_a?(Hash)
      Array(registros).filter_map { |r| r.is_a?(Hash) ? (r['registro'] || r) : nil }
    end

    def format_errors(erros)
      messages = Array(erros).map { |e| e.is_a?(Hash) ? e['erro'] : e }.compact
      messages.presence&.join('; ') || 'erro desconhecido'
    end
  end
end
