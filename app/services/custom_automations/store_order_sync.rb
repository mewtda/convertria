module CustomAutomations
  # Rotina dos pedidos da Belvedere: cruza os pedidos da Shopify separados nesse local com os pedidos do Tiny da 03 e
  # põe na fila os que podem passar para a 02 (StoreOrder). Desligada, nada é lido nem começa sozinho; o clique em
  # "Atualizar lista" só lista. O que alguém já começou continua (nova tentativa) nos dois casos.
  class StoreOrderSync
    LOOKBACK = 15.days

    def initialize(client, source: nil, shopify: nil, force: false)
      @client = client
      @source = source
      @shopify = shopify
      @force = force
    end

    def call
      @setting = CustomAutomationSetting.for(@client, StoreOrder::KIND)
      enabled = @setting.enabled?(default: false)
      resume
      return unless enabled || @force

      refresh
      @client.tiny_store_orders.where(status: 'pending').order(:id).each { |order| start(order) } if enabled
    end

    private

    def resume
      orders = @client.tiny_store_orders
      orders.to_retry.or(orders.stale).each { |order| start(order) }
    end

    def start(order)
      StoreOrder.start(order, review: order.review)
    rescue StoreOrder::Error
      nil
    end

    def refresh
      since = [StoreOrder::START_DATE, LOOKBACK.ago.to_date].max
      shopify.check_access!
      store_orders = shopify.store_orders(since:)
      rows = store_orders.any? ? source.orders(since:) : []
      # O mesmo pedido pode estar duas vezes na 03; vale o que não foi cancelado.
      by_key = rows.sort_by { |row| row['situacao'].to_i == Tiny::Sales::CANCELLED ? 0 : 1 }.index_by { |row| row.dig('ecommerce', 'numeroPedidoEcommerce').to_s.strip }
      @reimported = []
      missing = store_orders.reject do |order|
        row = by_key.values_at(*order.keys).compact.first
        save(order, row) if row
        row || order.cancelled
      end
      drop_moved(store_orders)
      record('refreshed_at' => Time.current.iso8601, 'last_error' => nil, 'missing_in_source' => missing.map(&:name).first(50),
             'reimported' => @reimported.first(50))
    rescue StoreOrderShopify::Error, StoreOrder::Error, Tiny::Sales::Error, Tiny::Oauth::Error => e
      record('last_error' => e.message)
    end

    def save(order, row)
      record = @client.tiny_store_orders.find_or_initialize_by(shopify_order_id: order.id)
      movable = row['situacao'].to_i.in?(StoreOrder::MOVABLE)
      # Já passou para a 02 e apareceu outro pedido aberto na 03: alguém precisa cancelar esse.
      @reimported << order.name if record.status == 'done' && movable
      return unless record.new_record? || record.status.in?(%w[waiting mixed pending])

      # Cancelado na loja, ou já tratado na 03 (faturado, enviado, cancelado): não é mais para passar.
      if order.cancelled || !movable
        record.destroy! if record.persisted?
        return
      end

      record.update!(source_order_id: row['id'].to_s, source_order_number: row['numeroPedido'].to_s, shopify_order_name: order.name,
                     order_date: order.date, customer_name: row.dig('cliente', 'nome'), total: row['valor'].to_d,
                     items: record.items.presence || shopify.find(order.id).items.map { |sku, quantity| { 'sku' => sku, 'quantity' => quantity } },
                     status: status_for(order))
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def status_for(order)
      return 'mixed' if order.mixed?

      order.paid ? 'pending' : 'waiting'
    end

    # A loja mudou o local de separação antes de o pedido passar: ele continua na 03.
    def drop_moved(store_orders)
      @client.tiny_store_orders.where(status: %w[waiting mixed pending], order_date: LOOKBACK.ago.to_date.next_day(2)..)
             .where.not(shopify_order_id: store_orders.map(&:id)).destroy_all
    end

    def record(values)
      @setting.reload if @setting.persisted?
      @setting.update!(settings: @setting.settings.merge(values), last_run_at: Time.current)
    end

    def shopify = @shopify ||= StoreOrderShopify.new(@client)
    def source = @source ||= StoreOrder.sales(@client, StoreOrder::SOURCE_CNPJ)
  end
end
