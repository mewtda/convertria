module BackInStock
  # Relatórios do "De volta ao estoque" no app Shopify da loja (abas Painel, Produtos, Pedidos de aviso, Avisos
  # enviados e Receita). Reaproveita Performance e Attribution do painel do Convertria.
  class AppReport
    PER_PAGE = 50
    STATUSES = %w[pending notified cancelled].freeze
    EMAIL_EVENTS = %w[delivery open click bounce complaint].freeze

    attr_reader :period

    def initialize(client, params = {})
      @client = client
      @params = params
      @period = Campaigns::Period.from_params(params)
      @page = [params[:pagina].to_i, 1].max
    end

    def performance = @performance ||= Performance.new(@client, period, sort: sort).call

    def overview
      result = performance
      totals = result.totals
      changes = %i[variants requests notified revenue].index_with { |field| result.change(field)&.round(1) }
      { totals: totals.to_h.merge(revenue: totals.revenue.to_f), changes:, funnel: result.funnel,
        waiting: { people: alerts.pending.count, variants: alerts.pending.distinct.count(:shopify_variant_id),
                   value: alerts.pending.sum(:price).to_f },
        top: variant_rows(alerts.pending.grouped_by_variant(sort).limit(5)) }
    end

    def products
      groups = alerts.pending.grouped_by_variant(sort)
      total = alerts.pending.distinct.count(:shopify_variant_id)
      result = performance
      { metrics: { conversion: result.conversion&.round(1), avg_notify_days: result.avg_notify_days&.round(1),
                   avg_age_days: result.avg_age_days&.round(1) },
        age_buckets: result.age_buckets.map { |b| b.merge(percent: b[:percent].round(1)) },
        rows: variant_rows(groups.offset((@page - 1) * PER_PAGE).limit(PER_PAGE)), **pagination(total) }
    end

    def requests
      scope = filtered_requests
      result = performance
      { by_day: result.requests_by_day, funnel: result.funnel, counts: alerts.where(created_at: period.time_range).group(:status).count,
        rows: scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE).map { |a| alert_row(a) }, **pagination(scope.count) }
    end

    def filtered_requests
      scope = alerts.where(created_at: period.time_range)
      scope = scope.where(status: @params[:status]) if @params[:status].presence_in(STATUSES)
      scope = scope.search(@params[:q].to_s.first(100)) if @params[:q].present?
      scope.order(created_at: :desc)
    end

    def notifications
      scope = notified_scope
      events = events_for(scope)
      total = scope.count
      result = performance
      opened = events.count { |_, types| types.include?('open') }
      clicked = events.count { |_, types| types.include?('click') }
      ordered = Attribution.new(@client).ordered_alert_ids(notified_at: period.time_range).to_set
      rows = scope.offset((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a
      row_events = events_for(alerts.where(id: rows.map(&:id)))
      { by_day: result.notified_by_day, avg_notify_days: result.avg_notify_days&.round(1),
        rates: { sent: total, opened:, clicked:, ordered: ordered.size,
                 open_rate: percent(opened, total), click_rate: percent(clicked, total), order_rate: percent(ordered.size, total) },
        rows: rows.map { |a| alert_row(a).merge(events: row_events.fetch(a.id, []), ordered: ordered.include?(a.id)) },
        **pagination(total) }
    end

    def notified_scope = alerts.notified.where(notified_at: period.time_range).order(notified_at: :desc)

    def revenue
      result = performance
      orders = revenue_orders
      { by_day: result.revenue_by_day.transform_values(&:to_f), conversion: result.conversion&.round(1),
        totals: { purchases: result.totals.purchases, revenue: result.totals.revenue.to_f },
        rows: orders.drop((@page - 1) * PER_PAGE).first(PER_PAGE), **pagination(orders.size) }
    end

    # Pedidos da loja que vieram depois de um aviso (até 7 dias), com o cliente e o produto avisado.
    def revenue_orders
      range = period.time_range
      sql = "SELECT DISTINCT ON (o.id) o.id, o.shopify_order_id, o.shopify_order_number, o.total_price, " \
            "o.shopify_creation_date AS ordered_at, a.email, a.product_title, a.variant_title, a.notified_at #{Attribution::SQL} " \
            'AND o.shopify_creation_date BETWEEN :from AND :to ORDER BY o.id, a.notified_at'
      rows = ActiveRecord::Base.connection.select_all(ActiveRecord::Base.sanitize_sql_array(
        [sql, { client_id: @client.id, from: range.begin || Time.zone.at(0), to: range.end }]
      ))
      rows.map do |r|
        { order_id: r['shopify_order_id'], order_number: r['shopify_order_number'], total: r['total_price'].to_f,
          ordered_at: r['ordered_at']&.in_time_zone&.iso8601, email: r['email'], product: r['product_title'],
          variant: r['variant_title'], notified_at: r['notified_at']&.in_time_zone&.iso8601 }
      end.sort_by { |r| r[:ordered_at].to_s }.reverse
    end

    def sort = @params[:ordem].presence_in(BackInStockAlert::SORTS.keys) || 'demand'

    def all_variants = variant_rows(alerts.pending.grouped_by_variant(sort))

    def notification_rows
      scope = notified_scope
      events = events_for(scope)
      ordered = Attribution.new(@client).ordered_alert_ids(notified_at: period.time_range).to_set
      scope.map { |a| alert_row(a).merge(events: events.fetch(a.id, []), ordered: ordered.include?(a.id)) }
    end

    private

    def alerts = @client.back_in_stock_alerts

    def variant_rows(groups)
      groups = groups.to_a
      ids = groups.map(&:shopify_variant_id)
      history = alerts.where(shopify_variant_id: ids).group(:shopify_variant_id).count
      notified = alerts.notified.where(shopify_variant_id: ids).group(:shopify_variant_id).count
      ages = alerts.pending.where(shopify_variant_id: ids).group(:shopify_variant_id)
                   .average(Arel.sql('EXTRACT(EPOCH FROM (NOW() - created_at)) / 86400'))
      stock = Product.where(client_id: @client.id, shopify_variant_id: ids.map(&:to_s)).pluck(:shopify_variant_id, :inventory_quantity).to_h
      groups.map do |g|
        qty = stock[g.shopify_variant_id.to_s]
        { variant_id: g.shopify_variant_id, product: g.product_title, variant: g.variant_title, sku: g.sku, image: g.image_url,
          price: g.price&.to_f, waiting: g.alerts_count, recent: g.recent_count, value: g.demand_value.to_f,
          avg_age_days: ages[g.shopify_variant_id]&.to_f&.round, history: history.fetch(g.shopify_variant_id, 0),
          notified: notified.fetch(g.shopify_variant_id, 0), stock: qty,
          since: g.first_requested_at&.iso8601 }
      end
    end

    def alert_row(alert)
      { id: alert.id, product: alert.product_title, variant: alert.variant_title, sku: alert.sku, image: alert.image_url,
        email: alert.email, phone: alert.phone, status: alert.status, created_at: alert.created_at.iso8601,
        notified_at: alert.notified_at&.iso8601, cancelled_at: alert.cancelled_at&.iso8601 }
    end

    def events_for(scope)
      EmailEvent.where(back_in_stock_alert_id: scope.select(:id)).group(:back_in_stock_alert_id)
                .pluck(:back_in_stock_alert_id, Arel.sql('ARRAY_AGG(DISTINCT event_type)')).to_h
    end

    def percent(part, total) = total.zero? ? 0 : (part * 100.0 / total).round(1)

    def pagination(total) = { page: @page, pages: [(total.to_f / PER_PAGE).ceil, 1].max, total: }
  end
end
