module CustomAutomations
  # Pedido do site separado na Belvedere: sai do Tiny da 03 e entra no da 02 (Fernanda Farah). A ordem dos passos protege
  # a venda: cria na 02, gera e emite a nota, e só com a nota autorizada cancela na 03 (a API do Tiny não exclui pedido);
  # depois baixa o estoque e marca Enviado na 02.
  #
  # Cada passo confere no Tiny o que já foi feito antes de fazer. Assim, tentar de novo depois de uma falha ou de uma
  # resposta perdida continua de onde parou, sem pedido nem nota em dobro.
  class StoreOrder
    KIND = 'tiny_store_orders'.freeze
    SOURCE_CNPJ = '20203489000378'.freeze # 03, e-commerce
    TARGET_CNPJ = '20203489000297'.freeze # 02, Belvedere
    # Pedidos anteriores ficam como estão.
    START_DATE = Date.new(2026, 12, 30)
    MOVABLE = [Tiny::Sales::OPEN, Tiny::Sales::APPROVED, Tiny::Sales::PREPARING].freeze
    MAX_ATTEMPTS = 6

    # Situações da nota na API v3.
    NOTE_PENDING = 1
    NOTE_REJECTED = 5
    NOTE_AUTHORIZED = [6, 7].freeze
    NOTE_IN_TRANSIT = [4, 9].freeze

    class Error < StandardError; end
    # Falta só o Tiny ou a SEFAZ responder: a rotina tenta de novo sozinha.
    class Wait < StandardError; end

    def self.sales(client, cnpj)
      account = client.tiny_accounts.find_by(cnpj:)
      raise Error, "Empresa #{cnpj} não cadastrada nas contas do Tiny." unless account
      raise Error, "#{account.name}: API v3 do Tiny não conectada (Integrações › Tiny)." unless account.connected?

      Tiny::Sales.new(account)
    end

    # review: para com a nota gerada e ainda não emitida, para alguém conferir no Tiny.
    def self.start(order, review: false)
      raise Error, "Pedido #{order.shopify_order_name}: #{order.status_label.downcase}, nada a fazer." unless order.claim!(review:)

      StoreOrderJob.perform_later(order.id)
    end

    def self.toggle_ignore(order)
      raise Error, 'Este pedido não pode ser ignorado.' unless order.ignorable?

      # De volta à lista, a próxima atualização diz se ele já pode passar.
      order.update!(status: order.status == 'ignored' ? 'waiting' : 'ignored', error_message: nil)
    end

    def initialize(order, source: nil, target: nil, shopify: nil)
      @order = order
      @source = source
      @target = target
      @shopify = shopify
    end

    # Já reservado (processing).
    def run
      return unless @order.status == 'processing'

      note = @order.note_id && target.invoice(@order.note_id)
      unless note && authorized?(note)
        original = check_source
        create_order(original) unless @order.target_order_id
        check_target(original)
        generate_note unless @order.note_id
        return @order.update!(status: 'review', attempts: 0) if @order.review

        emit_note
      end
      cancel_source
      post_stock
      target.set_situation(@order.target_order_id, Tiny::Sales::SHIPPED)
      @order.update!(status: 'done', attempts: 0, error_message: nil)
    rescue Wait, Tiny::Sales::Unclear, StoreOrderShopify::Unavailable => e
      retry_later(e.message)
    rescue Error, StoreOrderShopify::Error, Tiny::Sales::Error, Tiny::Oauth::Error => e
      @order.update!(status: 'error', error_message: e.message)
    end

    private

    def retry_later(message)
      attempts = @order.attempts + 1
      return @order.update!(status: 'retrying', attempts:, error_message: message) if attempts < MAX_ATTEMPTS

      @order.update!(status: 'error', attempts: 0, error_message: "#{message}. Parou depois de #{MAX_ATTEMPTS} tentativas.")
    end

    # ---- 1. o pedido ainda é da Belvedere, está pago e igual nas duas pontas

    def check_source
      sale = shopify.find(@order.shopify_order_id)
      raise Error, 'O pedido foi cancelado na Shopify.' if sale.cancelled
      raise Error, 'O pedido não está pago na Shopify.' unless sale.paid
      raise Error, 'O pedido não está mais separado só para a Belvedere na Shopify.' if !sale.store? || sale.mixed?

      original = source.order(@order.source_order_id)
      ensure_movable!(original)
      quantities = original['itens'].each_with_object(Hash.new(0)) { |i, sum| sum[i.dig('produto', 'sku').to_s.strip] += i['quantidade'].to_d }
      unless quantities == sale.items.transform_values(&:to_d)
        raise Error, "Os itens do pedido no Tiny da 03 não batem com os da Shopify (Tiny: #{describe(quantities)}; Shopify: #{describe(sale.items)})."
      end

      original
    end

    def describe(items) = items.map { |sku, quantity| "#{quantity.to_i}× #{sku.presence || 'sem SKU'}" }.join(', ')

    def ensure_movable!(original)
      return if original['situacao'].to_i.in?(MOVABLE) && original['idNotaFiscal'].to_i.zero?

      raise Error, 'O pedido já foi faturado, enviado ou cancelado no Tiny da 03. Confira antes de seguir, para não sair nota nas duas.'
    end

    # ---- 2. pedido na 02

    def create_order(original)
      created = existing_target(original)
      unless created
        items = target_items(original)
        @order.update!(items:)
        created = target.create_order(payload(original, contact_id(original['cliente']), items))
      end
      @order.update!(target_order_id: created['id'].to_s, target_order_number: created['numeroPedido'].to_s)
      # A conta pode baixar o estoque já na aprovação do pedido.
      @order.update!(stock_posted_at: Time.current) if stock_dropped?
    end

    def marker = "[convertria-03-#{@order.source_order_id}]"

    # Uma tentativa anterior pode ter criado o pedido sem a resposta chegar aqui.
    def existing_target(original)
      cpf = original.dig('cliente', 'cpfCnpj').to_s.gsub(/\D/, '')
      raise Error, 'O cliente do pedido está sem CPF/CNPJ no Tiny da 03.' if cpf.blank?

      target.orders(since: @order.created_at.to_date - 1, cpfCnpj: cpf).each do |row|
        next if row['situacao'].to_i == Tiny::Sales::CANCELLED

        detail = target.order(row['id'])
        return detail if detail['observacoesInternas'].to_s.include?(marker)
      end
      nil
    end

    # Guarda também o saldo de antes, para saber depois se a nota já baixou o estoque.
    def target_items(original)
      original['itens'].map do |item|
        sku = item.dig('produto', 'sku').to_s.strip
        found = target.products_with_code(sku).select { |p| p['sku'].to_s.strip == sku && p['tipoVariacao'] != 'P' }
        raise Error, "#{sku}: sem produto com este código no Tiny da 02. Cadastre lá e tente de novo." if found.empty?
        raise Error, "#{sku}: há mais de um produto com este código no Tiny da 02." if found.size > 1

        { 'sku' => sku, 'name' => item.dig('produto', 'descricao'), 'quantity' => item['quantidade'].to_i, 'unit_value' => item['valorUnitario'].to_d.to_s('F'),
          'info' => item['infoAdicional'], 'tiny_id' => found.first['id'].to_s, 'balance' => target.balance(found.first['id']).to_s('F') }
      end
    end

    # Atualiza o contato que já existe: a nota sai com o endereço do cadastro.
    def contact_id(customer)
      cpf = customer['cpfCnpj'].to_s.gsub(/\D/, '')
      data = customer.slice('nome', 'tipoPessoa', 'cpfCnpj', 'inscricaoEstadual', 'telefone', 'celular', 'email').compact_blank
                     .merge('endereco' => customer['endereco'].to_h.compact_blank)
      found = target.contacts(customer['cpfCnpj']).find { |c| c['cpfCnpj'].to_s.gsub(/\D/, '') == cpf }
      return target.create_contact(data)['id'] unless found

      target.update_contact(found['id'], data)
      found['id']
    end

    def payload(original, contact, items)
      note = "Pedido #{@order.shopify_order_name} do site, vindo do pedido #{@order.source_order_number} da 03"
      { data: original['data'], situacao: Tiny::Sales::APPROVED, idContato: contact.to_i, observacoes: original['observacoes'],
        observacoesInternas: "#{note} (Convertria) #{marker}", valorDesconto: original['valorDesconto'].to_f, valorFrete: original['valorFrete'].to_f,
        valorOutrasDespesas: original['valorOutrasDespesas'].to_f, enderecoEntrega: delivery(original['enderecoEntrega']),
        transportador: { fretePorConta: original.dig('transportador', 'fretePorConta') }.compact_blank, pagamento: payment(original['pagamento'].to_h),
        pagamentosIntegrados: original['pagamentosIntegrados'],
        itens: items.map do |i|
          { produto: { id: i['tiny_id'].to_i }, quantidade: i['quantity'], valorUnitario: i['unit_value'].to_f, infoAdicional: i['info'] }.compact_blank
        end }.compact_blank
    end

    # A leitura e a escrita do endereço usam nomes diferentes no Tiny.
    def delivery(address)
      address = address.to_h
      return if address['endereco'].blank?

      address.slice('endereco', 'complemento', 'bairro', 'municipio', 'cep', 'uf', 'nomeDestinatario', 'cpfCnpj', 'tipoPessoa')
             .merge('enderecoNro' => address['numero'], 'fone' => address['telefone'], 'ie' => address['inscricaoEstadual']).compact_blank
    end

    def payment(data)
      installments = Array(data['parcelas']).map do |p|
        p.slice('dias', 'data', 'valor', 'observacoes').compact.merge('formaRecebimento' => method_for(p['formaRecebimento'])).compact
      end
      { 'formaRecebimento' => method_for(data['formaRecebimento']), 'parcelas' => installments }.compact_blank
    end

    # O id da forma de recebimento muda de uma conta para a outra; o nome é o que as duas têm em comum.
    def method_for(method)
      name = EntryNote.normalize(method.to_h['nome'])
      return if name.blank?

      found = target.payment_methods.find { |m| EntryNote.normalize(m['nome']) == name }
      raise Error, "Forma de recebimento \"#{method['nome']}\" não existe no Tiny da 02. Cadastre lá com o mesmo nome e tente de novo." unless found

      { 'id' => found['id'] }
    end

    def check_target(original)
      created = target.order(@order.target_order_id)
      raise Error, "O pedido #{@order.target_order_number} foi cancelado no Tiny da 02." if created['situacao'].to_i == Tiny::Sales::CANCELLED

      # A nota pode ter sido gerada sem a resposta chegar, ou à mão.
      @order.update!(note_id: created['idNotaFiscal'].to_s) if @order.note_id.nil? && created['idNotaFiscal'].to_i.positive?
      totals = [created, original].map { |o| o['valorTotalPedido'].to_d }
      return if (totals.first - totals.last).abs <= 0.01

      raise Error, "O total do pedido #{@order.target_order_number} na 02 (#{totals.first.to_s('F')}) é diferente do da 03 (#{totals.last.to_s('F')}). Corrija na 02 e tente de novo."
    end

    # ---- 3. nota

    def generate_note
      note = target.generate_invoice(@order.target_order_id)
      raise Tiny::Sales::Unclear, 'O Tiny não devolveu a nota gerada' if note['id'].blank?

      @order.update!(note_id: note['id'].to_s, note_number: note['numero'].to_s)
    end

    def emit_note
      note = target.invoice(@order.note_id)
      situation = note['situacao'].to_i
      if situation.in?([NOTE_PENDING, NOTE_REJECTED])
        # Última conferência: daqui em diante a venda passa a ser da 02.
        ensure_movable!(source.order(@order.source_order_id))
        refresh_balances
        target.emit_invoice(@order.note_id)
        note = target.invoice(@order.note_id)
        situation = note['situacao'].to_i
      end
      raise Wait, 'A nota foi enviada e a SEFAZ ainda não respondeu' if situation.in?(NOTE_IN_TRANSIT)
      raise Error, "A nota #{note['numero']} da 02 não foi autorizada (situação #{situation} no Tiny). Veja o motivo lá, corrija e tente de novo." unless authorized?(note)

      @order.update!(note_number: note['numero'].to_s, access_key: note['chaveAcesso'])
    end

    def authorized?(note) = note['situacao'].to_i.in?(NOTE_AUTHORIZED)

    # ---- 4. cancela na 03

    def cancel_source
      return if @order.source_cancelled_at

      original = source.order(@order.source_order_id)
      if original['situacao'].to_i != Tiny::Sales::CANCELLED
        ensure_movable!(original)
        source.set_situation(@order.source_order_id, Tiny::Sales::CANCELLED)
      end
      @order.update!(source_cancelled_at: Time.current)
    end

    # ---- 5. estoque

    # A conta pode estar configurada para baixar o estoque ao emitir a nota: só lança se o saldo não tiver caído.
    def post_stock
      return if @order.stock_posted_at

      target.post_invoice_stock(@order.note_id) unless stock_dropped?
      @order.update!(stock_posted_at: Time.current)
    end

    def stock_dropped?
      dropped = @order.items.group_by { |i| i['tiny_id'] }.map do |id, items|
        target.balance(id) <= items.first['balance'].to_d - items.sum { |i| i['quantity'].to_i }
      end
      raise Error, 'O estoque da 02 baixou só para parte dos itens. Confira no Tiny da 02.' if dropped.uniq.size > 1

      dropped.first
    end

    # Entre criar e emitir podem passar dias (conferência): vale o saldo de logo antes da emissão.
    def refresh_balances
      return if @order.stock_posted_at

      @order.update!(items: @order.items.map { |i| i.merge('balance' => target.balance(i['tiny_id']).to_s('F')) })
    end

    def source = @source ||= self.class.sales(@order.client, SOURCE_CNPJ)
    def target = @target ||= self.class.sales(@order.client, TARGET_CNPJ)
    def shopify = @shopify ||= StoreOrderShopify.new(@order.client)
  end
end
