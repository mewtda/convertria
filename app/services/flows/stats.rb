module Flows
  # Números do funil: por passo (envios, aberturas, cliques, vendas) e no total. Venda = pedido não cancelado
  # da pessoa até 7 dias depois de um envio do funil, creditado ao último envio antes dele.
  class Stats
    ATTRIBUTION_DAYS = 7

    def initialize(flow)
      @flow = flow
    end

    def by_step
      @by_step ||= begin
        rows = Hash.new { |h, k| h[k] = { 'sent' => 0, 'opened' => 0, 'clicked' => 0, 'orders' => 0, 'revenue' => 0.0 } }
        flow.deliveries.sent.group(:step_id).count.each { |step, count| rows[step]['sent'] = count }
        engagement.each { |(step, type), count| rows[step][type == 'open' ? 'opened' : 'clicked'] = count }
        attributed.each do |row|
          rows[row['step_id']]['orders'] += 1
          rows[row['step_id']]['revenue'] = (rows[row['step_id']]['revenue'] + row['total_price'].to_f).round(2)
        end
        rows.to_h
      end
    end

    def totals
      counts = flow.runs.group(:status).count
      { 'active' => counts.fetch('active', 0), 'completed' => counts.fetch('completed', 0), 'exited' => counts.fetch('exited', 0),
        'sent' => flow.deliveries.sent.count, 'orders' => attributed.size,
        'revenue' => attributed.sum { |row| row['total_price'].to_f }.round(2) }
    end

    private

    attr_reader :flow

    def engagement
      EmailEvent.joins(:flow_delivery).where(flow_deliveries: { flow_id: flow.id }, event_type: %w[open click])
                .group('flow_deliveries.step_id', :event_type).distinct.count(:flow_delivery_id)
    end

    def attributed
      @attributed ||= ActiveRecord::Base.connection.select_all(ActiveRecord::Base.sanitize_sql_array([<<~SQL.squish, flow.id])).to_a
        SELECT DISTINCT ON (o.id) o.id, o.total_price, d.step_id
        FROM orders o
        JOIN customer_profiles cp ON cp.client_id = o.client_id
          AND (o.customer_id = cp.customer_id OR o.customer_id = ANY(cp.merged_customer_ids))
        JOIN flow_runs r ON r.customer_profile_id = cp.id
        JOIN flow_deliveries d ON d.flow_run_id = r.id AND d.status = 'sent'
        WHERE d.flow_id = ? AND o.cancelled_at IS NULL
          AND o.shopify_creation_date >= d.sent_at
          AND o.shopify_creation_date < d.sent_at + INTERVAL '#{ATTRIBUTION_DAYS} days'
        ORDER BY o.id, d.sent_at DESC
      SQL
    end
  end
end
