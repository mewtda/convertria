module CustomAutomations
  # Transferência de uma ordem de compra da 01 para a 03, um passo por vez (TinyTransfer::STEPS): gera a nota de saída
  # CFOP 5152 pelo custo da compra, emite na SEFAZ, inclui o XML na 03 e lança o estoque no depósito padrão da 03.
  class PurchaseTransfer
    KIND = 'tiny_purchase_transfer'.freeze
    # Decisão do cliente: só ordens a partir desta data.
    START_DATE = Date.new(2026, 12, 1)
    SOURCE_CNPJ = '20203489000106'.freeze
    TARGET_CNPJ = '20203489000378'.freeze
    DEPOSIT = 'Fullfillment Log+'.freeze
    TIME_ZONE = 'America/Sao_Paulo'.freeze
    MAX_ITEMS = 990
    # Sem resposta clara: o Tiny pode ter feito o que pedimos.
    UNCERTAIN = [Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError, TinyApi::UnclearResponse, Tiny::Notes::Unclear].freeze

    class Error < StandardError; end
    class Unclear < StandardError; end

    def self.token(client, cnpj, env) = client.tiny_accounts.find_by(cnpj:)&.api_token.presence || ENV.fetch(env, nil)

    def initialize(transfer, source: nil, target: nil, orders: nil, shopify: nil, notes: nil)
      @notes = notes
      @transfer = transfer
      @client = transfer.client
      @source = source
      @target = target
      @orders = orders
      @shopify = shopify
    end

    def run(step)
      from, running = TinyTransfer::STEPS.fetch(step)
      # O worker reiniciou no meio: o job volta, mas o passo pode ter sido feito.
      started = TinyTransfer.where(id: @transfer.id, status: running, step_started_at: nil).update_all(step_started_at: Time.current)
      @transfer.reload
      return interrupted(step, from, running) if started.zero?

      send(step)
    rescue Unclear => e
      @transfer.update!(status: "check_#{running}", error_message: e.message)
    rescue StandardError => e
      @transfer.update!(status: from, error_message: e.message.truncate(500))
      raise unless [Error, TinyApi::Error, Tiny::PurchaseOrders::Error, Tiny::Oauth::Error, Tiny::Notes::Error].any? { |type| e.is_a?(type) }
    end

    def stock_snapshot
      skus = @transfer.items.pluck('sku').uniq
      shopify_stock = shopify_quantities(skus)
      skus.to_h do |sku|
        id = @transfer.items.find { |item| item['sku'] == sku }['target_id']
        product = target.stock(id)
        deposit = Array(product['depositos']).map { |d| d['deposito'] || d }.find { |d| d['nome'] == DEPOSIT }
        [sku, { 'deposit' => deposit&.dig('saldo'), 'tiny' => product['saldo'], 'reserved' => product['saldoReservado'],
                'shopify' => shopify_stock[sku] }]
      end
    end

    private

    def interrupted(step, from, running)
      return unless @transfer.status == running

      # Emitir de novo é seguro: o Tiny recusa nota já emitida. Nos outros, alguém confere.
      status = step == 'emit' ? from : "check_#{running}"
      @transfer.update!(status:, error_message: 'O painel reiniciou no meio deste passo.')
    end

    # ---- 1. nota de saída na 01 (sem emitir)

    def create_note
      raise Error, FernandaFarahTransferNote::NATUREZA_MISSING unless FernandaFarahTransferNote.natureza_id

      check_companies
      items = build_items
      @transfer.update!(items:, note_total: items.sum { |i| (i['quantity'].to_d * i['unit_value'].to_d).round(2) })
      registro = unclear('Pode existir uma nota pendente desta ordem no Tiny da 01.') { source.create_invoice(payload(items)) }
      raise Unclear, 'O Tiny aceitou a nota, mas não devolveu o id dela.' if registro['id'].blank?

      @transfer.update!(status: 'created', out_note_id: registro['id'].to_s, out_note_number: registro['numero'].to_s)
    end

    def check_companies
      { source => SOURCE_CNPJ, target => TARGET_CNPJ }.each do |api, cnpj|
        found = api.account_info['cnpj_cpf'].to_s.gsub(/\D/, '')
        raise Error, "O token configurado para #{cnpj} é de outra empresa (#{found})." if found != cnpj
      end
    end

    def build_items
      @transfer.update!(lines: order_lines) if @transfer.lines.empty?
      lines = @transfer.lines
      raise Error, 'A ordem não tem itens.' if lines.empty?
      raise Error, "A nota teria #{lines.size} itens; o limite é #{MAX_ITEMS}." if lines.size > MAX_ITEMS

      problems = []
      items = lines.filter_map { |line| build_item(line, problems) }
      raise Error, problems.uniq.join(' ').truncate(500) if problems.any?

      items
    end

    # Ordem lida pela API v3: as linhas vêm do Tiny na hora de gerar a nota.
    def order_lines
      order = orders.find(@transfer.tiny_order_id)
      raise Error, 'A ordem de compra não está mais como Atendida no Tiny.' if order['situacao'].to_s != Tiny::PurchaseOrders::FULFILLED.to_s

      Array(order['itens']).map do |line|
        title = line.dig('produto', 'descricao').presence || line.dig('produto', 'sku')
        id = line.dig('produto', 'id')
        sku = id.present? ? source.product(id)['codigo'].to_s.strip : ''
        raise Error, "#{title}: sem produto com SKU na 01." if sku.blank?
        raise Error, "#{sku}: sem quantidade ou sem custo na ordem." unless line['quantidade'].to_d.positive? && line['preco'].to_d.positive?

        { 'sku' => sku, 'quantity' => line['quantidade'].to_d.to_s('F'), 'unit_value' => line['preco'].to_d.round(4).to_s('F') }
      end
    end

    def build_item(line, problems)
      sku = line['sku']
      product = source.find_product_by_code(sku)
      destination = target.find_product_by_code(sku)
      problems << "#{sku}: não existe na 01." if product.nil?
      problems << "#{sku}: não existe na 03." if destination.nil?
      return if product.nil? || destination.nil?

      problems << "#{sku}: sem NCM na 01." if product['ncm'].blank?
      { 'sku' => sku, 'title' => product['nome'], 'quantity' => line['quantity'].delete_suffix('.0'),
        'unit_value' => line['unit_value'], 'ncm' => product['ncm'], 'gtin' => product['gtin'].to_s,
        'unit' => product['unidade'].presence || 'UN', 'origin' => product['origem'].to_s, 'target_id' => destination['id'].to_s }
    end

    def payload(items)
      now = Time.current.in_time_zone(TIME_ZONE)
      { 'nota_fiscal' => {
        'tipo' => 'S', 'id_natureza_operacao' => FernandaFarahTransferNote.natureza_id,
        'data_emissao' => now.strftime('%d/%m/%Y'), 'data_entrada_saida' => now.strftime('%d/%m/%Y'),
        'hora_entrada_saida' => now.strftime('%H:%M'), 'cliente' => recipient, 'frete_por_conta' => 'S', 'valor_frete' => '0',
        'finalidade' => '1', 'obs' => "Transferência referente à ordem de compra #{@transfer.order_number}.",
        'itens' => items.map do |i|
          { 'item' => { 'codigo' => i['sku'], 'descricao' => i['title'], 'unidade' => i['unit'], 'quantidade' => i['quantity'],
                        'valor_unitario' => i['unit_value'], 'tipo' => 'P', 'origem' => i['origin'], 'ncm' => i['ncm'], 'gtin_ean' => i['gtin'] } }
        end
      } }
    end

    def recipient
      info = target.account_info
      { 'nome' => info['razao_social'], 'tipo_pessoa' => 'J', 'cpf_cnpj' => info['cnpj_cpf'], 'ie' => info['inscricao_estadual'],
        'atualizar_cliente' => 'N' }.merge(info.slice('endereco', 'numero', 'complemento', 'bairro', 'cep', 'cidade', 'fone', 'email'))
                                    .merge('uf' => info['estado'])
    end

    # ---- 2. emissão na SEFAZ

    def emit
      begin
        source.emit_invoice(@transfer.out_note_id)
      rescue TinyApi::Error => e
        raise unless e.message.include?('apenas notas pendentes ou rejeitadas podem ser enviadas')
      rescue *UNCERTAIN
        nil # o XML abaixo diz se a nota saiu
      end
      authorized_xml
      @transfer.update!(status: 'emitted', emitted_at: Time.current)
    end

    # XML autorizado, da 01 para a 03. É o que vai para a 03, sem nenhuma alteração.
    def authorized_xml
      xml = source.invoice_xml(@transfer.out_note_id)
      doc = Nokogiri::XML(xml.to_s).remove_namespaces!
      raise Error, 'A nota ainda não está autorizada na SEFAZ. Confira no Tiny da 01 e tente de novo.' unless doc.at_xpath('//protNFe//cStat')&.text.in?(%w[100 150])
      raise Error, 'O XML não é uma nota da 01 para a 03.' if [doc.at_xpath('//emit/CNPJ')&.text, doc.at_xpath('//dest/CNPJ')&.text] !=
                                                             [SOURCE_CNPJ, TARGET_CNPJ]

      xml
    end

    # ---- 3. entrada na 03 e estoque

    def import
      xml = authorized_xml
      @transfer.update!(stock_before: stock_snapshot)
      id = unclear('A nota pode já ter entrado no Tiny da 03.') { notes.import_supplier_xml(xml) }
      raise Unclear, 'O Tiny aceitou o XML, mas não devolveu o id da nota de entrada.' if id.blank?

      @transfer.update!(status: 'imported', in_note_id: id)
      PurchaseTransferJob.perform_later(@transfer.id, 'post_stock') if @transfer.claim!('post_stock')
    end

    def post_stock
      unclear('O estoque pode já ter sido lançado na 03.') { target.post_invoice_stock(@transfer.in_note_id) }
      @transfer.update!(status: 'completed', stock_posted_at: Time.current)
      PurchaseTransferStockJob.schedule(@transfer)
    end

    def unclear(hint)
      yield
    rescue *UNCERTAIN
      raise Unclear, "O Tiny não respondeu direito. #{hint}"
    end

    # ---- estoque e contas

    def shopify_quantities(skus)
      skus.each_slice(50).with_object({}) do |slice, found|
        query = slice.map { |sku| "sku:\"#{sku}\"" }.join(' OR ')
        data = shopify.query("{ productVariants(first: 250, query: #{query.to_json}) { nodes { sku inventoryQuantity } } }")
        data['productVariants']['nodes'].each { |v| found[v['sku']] = v['inventoryQuantity'] if slice.include?(v['sku']) }
      end
    end

    def source = @source ||= TinyApi.new(self.class.token(@client, SOURCE_CNPJ, 'FERNANDA_FARAH_TINY_MATRIZ_TOKEN'))
    def target = @target ||= TinyApi.new(self.class.token(@client, TARGET_CNPJ, 'FERNANDA_FARAH_TINY_ECOMMERCE_TOKEN'))
    def shopify = @shopify ||= Shopify::Client.new(@client)

    # Inclusão do XML na 03 pela API v3 (a v2 não tem mais).
    def notes
      @notes ||= begin
        account = @client.tiny_accounts.find_by(cnpj: TARGET_CNPJ)
        raise Error, 'Cadastre a conta 03 do Tiny no cliente.' unless account

        Tiny::Notes.new(account)
      end
    end

    def orders
      @orders ||= begin
        account = PurchaseTransferSync.source_account(@client)
        raise Error, 'Conecte a conta 01 do Tiny no cadastro do cliente.' unless account&.connected?

        Tiny::PurchaseOrders.new(account)
      end
    end

  end
end
