module CustomAutomations
  # Atualiza a lista de ordens de compra atendidas na 01. Só lê o Tiny: nenhuma nota é criada aqui.
  class PurchaseTransferSync
    KIND = 'tiny_purchase_transfer'.freeze
    # Decisão do cliente: só ordens a partir desta data.
    START_DATE = Date.new(2026, 12, 1)
    SOURCE_CNPJ = '20203489000106'.freeze
    TARGET_CNPJ = '20203489000378'.freeze

    def initialize(client, orders: nil)
      @client = client
      @orders = orders
    end

    def self.source_account(client) = client.tiny_accounts.find_by(cnpj: SOURCE_CNPJ)

    def call
      account = self.class.source_account(@client)
      return if @orders.nil? && !account&.connected?

      (@orders || Tiny::PurchaseOrders.new(account)).fulfilled(since: START_DATE).each { |order| save(order) }
      record('refreshed_at' => Time.current.iso8601, 'last_error' => nil)
    rescue Tiny::PurchaseOrders::Error, Tiny::Oauth::Error => e
      record('last_error' => e.message)
    end

    private

    def save(order)
      date = Date.iso8601(order['data'].to_s.first(10))
      return if date < START_DATE || order['situacao'].to_s != Tiny::PurchaseOrders::FULFILLED.to_s

      transfer = @client.tiny_transfers.find_or_initialize_by(tiny_order_id: order['id'].to_s)
      transfer.update!(order_number: order['numero'] || order['numeroPedido'], order_date: date,
                       supplier: order.dig('contato', 'nome'), order_total: order['totalPedidoCompra'])
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def record(values)
      setting = CustomAutomationSetting.for(@client, KIND)
      setting.update!(settings: setting.settings.merge(values))
    end
  end
end
