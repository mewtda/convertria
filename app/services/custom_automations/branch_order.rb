module CustomAutomations
  # Venda entre filiais → compra (Fernanda Farah, temporário): a cada 10 min lê, no Tiny de cada empresa, os pedidos de
  # venda feitos para outra empresa do cliente (o cliente do pedido tem o CNPJ dela). Quando o pedido fica "Enviado",
  # gera na empresa compradora uma ordem de compra com os mesmos itens, quantidades e valores, com a vendedora como
  # fornecedor. Cada pedido gera uma ordem só: o claim reserva o passo e, sem resposta clara do Tiny, a linha espera
  # alguém conferir no Tiny antes de tentar de novo.
  class BranchOrder
    KIND = 'tiny_branch_orders'.freeze
    START_DATE = Date.new(2026, 12, 16)
    # Situações do pedido de venda (v2) que geram a compra. "Entregue" entra para não perder o pedido que passar de
    # "Enviado" para "Entregue" entre duas rodadas.
    SHIPPED = %w[enviado entregue].freeze
    MAX_PAGES = 20

    class Error < StandardError; end

    def self.token(account) = EntryNote.token(account)
    # Endereço do webhook "situação de pedido" de cada empresa, para cadastrar no Tiny dela.
    def self.webhook_token(account) = account.signed_id(purpose: :tiny_webhook)
    def self.shipped?(situacao) = I18n.transliterate(situacao.to_s).downcase.strip.in?(SHIPPED)

    # Rotina (Registry): atualiza a lista e põe na fila os pedidos enviados.
    class Sync
      def initialize(client, apis: nil, force: false)
        @client = client
        @apis = apis || {}
        @force = force
      end

      def call
        @setting = CustomAutomationSetting.for(@client, KIND)
        return unless @force || @setting.enabled?(default: true)

        accounts = @client.tiny_accounts.to_a
        errors = accounts.filter_map do |seller|
          api = @apis[seller.cnpj] || (token = BranchOrder.token(seller)) && TinyApi.new(token)
          next unless api

          (accounts - [seller]).each { |buyer| sync_pair(api, seller, buyer) }
          nil
        rescue TinyApi::Error => e
          "#{seller.name}: #{e.message}"
        end
        @client.tiny_branch_orders.where(status: 'pending').find_each do |order|
          BranchOrder.start(order)
        rescue Error
          nil
        end
        record('refreshed_at' => Time.current.iso8601, 'last_error' => errors.join(' ').presence)
      end

      # Aviso do Tiny (webhook) de que pedidos de `seller` mudaram: relê cada um no Tiny e, se já foi enviado para outra
      # empresa do cliente, gera a compra na hora. Sem id no aviso, faz a rodada inteira.
      def sync_orders(seller, ids)
        @setting = CustomAutomationSetting.for(@client, KIND)
        return unless @force || @setting.enabled?(default: true)
        return call if ids.empty?

        api = @apis[seller.cnpj] || (token = BranchOrder.token(seller)) && TinyApi.new(token)
        return unless api

        ids.each do |id|
          detail = api.sales_order(id)
          cnpj = detail['cliente'].to_h['cpf_cnpj'].to_s.gsub(/\D/, '')
          buyer = @client.tiny_accounts.where.not(id: seller.id).find_by(cnpj:)
          next unless buyer

          order = consider(api, detail, seller, buyer)
          BranchOrder.start(order) if order&.status == 'pending'
        rescue TinyApi::Error, Error
          nil
        end
      end

      private

      def sync_pair(api, seller, buyer)
        page = 1
        loop do
          rows, pages = api.sales_orders_page(buyer.cnpj, START_DATE, page)
          rows.each { |row| consider(api, row, seller, buyer) }
          break if page >= [pages, MAX_PAGES].min

          page += 1
        end
      end

      def consider(api, row, seller, buyer)
        date = Date.strptime(row['data_pedido'].to_s, '%d/%m/%Y')
        return if date < START_DATE

        order = @client.tiny_branch_orders.find_or_initialize_by(source_account: seller, sales_order_id: row['id'].to_s)
        order.assign_attributes(tiny_account: buyer, sales_order_number: row['numero'], order_date: date, sales_status: row['situacao'])
        # Enquanto não gera, os itens seguem o pedido (ele ainda pode mudar até o envio).
        if order.new_record? || (order.status == 'waiting' && BranchOrder.shipped?(row['situacao']))
          detail = api.sales_order(row['id'])
          return unless detail['cliente'].to_h['cpf_cnpj'].to_s.gsub(/\D/, '') == buyer.cnpj

          order.assign_attributes(total: detail['total_pedido'].to_d, items: BranchOrder.items(detail))
        end
        order.status = 'pending' if order.status == 'waiting' && BranchOrder.shipped?(row['situacao'])
        order.save!
        order
      rescue ActiveRecord::RecordNotUnique, Date::Error
        nil
      end

      def record(values)
        @setting.reload if @setting.persisted?
        @setting.update!(settings: @setting.settings.merge(values), last_run_at: Time.current)
      end
    end

    def self.items(detail)
      Array(detail['itens']).map { |i| i['item'] || i }.map do |i|
        { 'code' => i['codigo'].to_s, 'name' => i['descricao'], 'quantity' => i['quantidade'].to_d.to_s('F').delete_suffix('.0'),
          'unit_value' => i['valor_unitario'].to_d.to_s('F') }
      end
    end

    # Reserva e põe na fila (clique ou rotina).
    def self.start(order)
      raise Error, "Pedido #{order.sales_order_number}: #{order.status_label.downcase}, nada a gerar." unless order.claim!

      BranchOrderJob.perform_later(order.id)
    end

    # Conferência depois de uma resposta sem clareza: a ordem foi (com o id, se souber) ou não foi criada.
    def self.resolve(order, done, purchase_order_id = nil)
      raise Error, 'Nada a conferir neste pedido.' unless order.needs_check?

      if done
        order.update!(status: 'created', error_message: nil, purchase_order_id: purchase_order_id.to_s.strip.presence || order.purchase_order_id)
      else
        order.update!(status: 'pending', error_message: nil)
        start(order)
      end
    end

    def self.toggle_ignore(order)
      raise Error, 'Este pedido não pode ser ignorado.' unless order.status.in?(TinyBranchOrder::IGNORABLE)

      back = BranchOrder.shipped?(order.sales_status) ? 'pending' : 'waiting'
      order.update!(status: order.status == 'ignored' ? back : 'ignored', error_message: nil)
    end

    def self.as_json(order)
      { id: order.id, number: order.sales_order_number, route: order.route, order_date: order.order_date, sales_status: order.sales_status,
        total: order.total, status: order.status, status_label: order.status_label, tone: order.tag_class, running: order.running?,
        needs_check: order.needs_check?, creatable: order.status.in?(TinyBranchOrder::CREATABLE), ignorable: order.status.in?(TinyBranchOrder::IGNORABLE),
        purchase_order_id: order.purchase_order_id, purchase_order_number: order.purchase_order_number, error: order.error_message,
        items: order.items.map { |i| i.slice('code', 'name', 'quantity', 'unit_value', 'tiny_id') } }
    end

    def initialize(order, buyer_api: nil, purchase_orders: nil)
      @order = order
      @buyer_api = buyer_api
      @purchase_orders = purchase_orders
    end

    # Já reservado (creating). Erro de cadastro fica para o botão; resposta sem clareza pede conferência.
    def run
      return unless @order.status == 'creating'

      supplier = buyer_api.find_contact_id(@order.source_account.cnpj)
      raise Error, "Não há contato com o CNPJ #{@order.source_account.formatted_cnpj} em #{@order.tiny_account.name}. Cadastre o fornecedor lá e clique em Tentar de novo." unless supplier

      items = @order.items.map { |item| item.merge('tiny_id' => product_id(item['code'])) }
      @order.update!(items:)
      missing = items.reject { |i| i['tiny_id'] }.map { |i| i['code'] }
      raise Error, "#{missing.join(', ')}: sem produto com este código em #{@order.tiny_account.name}. Cadastre lá e clique em Tentar de novo." if missing.any?

      result = purchase_orders.create(payload(supplier, items))
      @order.update!(status: 'created', purchase_order_id: result['id'].to_s, purchase_order_number: result['numeroPedido'].to_s.presence, error_message: nil)
    rescue Tiny::PurchaseOrders::Unclear => e
      @order.update!(status: 'check_creating', error_message: "#{e.message}. Confira em #{@order.tiny_account.name} se a ordem de compra do pedido #{@order.sales_order_number} foi criada.")
    rescue Error, TinyApi::Error, Tiny::PurchaseOrders::Error, Tiny::Oauth::Error => e
      @order.update!(status: 'error', error_message: e.message)
    end

    private

    def product_id(code)
      buyer_api.products_with_code(code).find { |p| p['tipoVariacao'] != 'P' }&.dig('id')&.to_s
    end

    def payload(supplier, items)
      note = "Pedido de venda #{@order.sales_order_number} de #{@order.source_account.name} (gerado pelo Convertria)"
      { data: Time.zone.today.iso8601, contato: { id: supplier.to_i }, observacoes: note, observacoesInternas: note,
        itens: items.map { |i| { produto: { id: i['tiny_id'].to_i }, quantidade: i['quantity'].to_d.to_f, valor: i['unit_value'].to_d.to_f } } }
    end

    def buyer_api
      @buyer_api ||= begin
        token = self.class.token(@order.tiny_account)
        raise Error, "#{@order.tiny_account.name}: sem token da API v2 do Tiny." unless token

        TinyApi.new(token)
      end
    end

    def purchase_orders
      @purchase_orders ||= begin
        raise Error, "#{@order.tiny_account.name}: API v3 do Tiny não conectada (Integrações › Tiny)." unless @order.tiny_account.connected?

        Tiny::PurchaseOrders.new(@order.tiny_account)
      end
    end
  end
end
