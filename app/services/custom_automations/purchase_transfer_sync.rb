module CustomAutomations
  # Atualiza a lista de ordens de compra atendidas na 01. Só lê o Tiny: nenhuma nota é criada aqui.
  class PurchaseTransferSync
    def initialize(client, orders: nil)
      @client = client
      @orders = orders
    end

    def self.source_account(client) = client.tiny_accounts.find_by(cnpj: PurchaseTransfer::SOURCE_CNPJ)

    def call
      account = self.class.source_account(@client)
      return if @orders.nil? && !account&.connected?

      (@orders || Tiny::PurchaseOrders.new(account)).fulfilled(since: PurchaseTransfer::START_DATE).each { |order| save(order) }
      record('refreshed_at' => Time.current.iso8601, 'last_error' => nil)
    rescue Tiny::PurchaseOrders::Error, Tiny::Oauth::Error => e
      record('last_error' => e.message)
    end

    private

    def save(order)
      date = Date.iso8601(order['data'].to_s.first(10))
      return if date < PurchaseTransfer::START_DATE || order['situacao'].to_s != Tiny::PurchaseOrders::FULFILLED.to_s
      # Compras geradas pela antiga "Venda → Compra" (TinyBranchOrder) já vieram da outra filial: não voltam para ela.
      return if @client.tiny_branch_orders.exists?(purchase_order_id: order['id'].to_s)

      number = (order['numero'] || order['numeroPedido']).to_s
      # A mesma ordem já informada à mão não vira uma segunda linha (nem uma segunda nota).
      return if number.present? && @client.tiny_transfers.where(order_number: number).where.not(tiny_order_id: order['id'].to_s).exists?

      transfer = @client.tiny_transfers.find_or_initialize_by(tiny_order_id: order['id'].to_s)
      transfer.update!(order_number: number.presence, order_date: date,
                       supplier: order.dig('contato', 'nome'), order_total: order['totalPedidoCompra'])
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def record(values)
      setting = CustomAutomationSetting.for(@client, PurchaseTransfer::KIND)
      setting.update!(settings: setting.settings.merge(values))
    end
  end
end
