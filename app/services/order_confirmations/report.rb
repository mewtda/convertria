module OrderConfirmations
  # Relatório da automação num período (pela data do pagamento): números, por dia, por mensagem e a lista.
  class Report
    PERIODS = [7, 30, 90].freeze
    COUNTS = {
      total: 'COUNT(*)', sent: 'COUNT(sent_at)', delivered: 'COUNT(delivered_at)', read: 'COUNT(read_at)',
      clicked: 'COUNT(clicked_at)',
      subscribed: "COUNT(*) FILTER (WHERE newsletter_status = 'subscribed')",
      newsletter_pending: "COUNT(*) FILTER (WHERE newsletter_status = 'pending')",
      pending: "COUNT(*) FILTER (WHERE status = 'pending')",
      failed: "COUNT(*) FILTER (WHERE status IN ('failed', 'expired'))",
      cancelled: "COUNT(*) FILTER (WHERE status = 'cancelled')"
    }.freeze

    attr_reader :from, :to

    def initialize(client, from:, to:)
      @client = client
      @from = from
      @to = to
    end

    def scope = @client.order_confirmation_deliveries.where(confirmed_at: from..to)

    def filter(status: nil, q: nil)
      list = scope.includes(order_confirmation_message: :whatsapp_template).search(q)
      list = list.where(status:) if OrderConfirmationDelivery::STATUSES.key?(status)
      list.order(confirmed_at: :desc, id: :desc)
    end

    def summary
      @summary ||= counts(scope).merge(
        orders: scope.distinct.count(:shopify_order_id),
        median_minutes: scope.accepted.pick(Arel.sql('PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM sent_at - confirmed_at) / 60)'))&.round
      )
    end

    # [mensagem (nil = removidas), números]
    def by_message(messages)
      messages.map { |m| [m, counts(scope.where(order_confirmation_message_id: m.id))] }
              .push([nil, counts(scope.where(order_confirmation_message_id: nil))])
              .reject { |message, numbers| message.nil? && numbers[:total].zero? }
    end

    def failure_reasons(limit = 8)
      scope.where(status: %w[failed expired]).group(:error_message).order(Arel.sql('COUNT(*) DESC')).limit(limit).count
    end

    def daily
      rows = scope.pluck(:confirmed_at, :sent_at, :read_at, :status).group_by { |row| row[0].in_time_zone.to_date }
      days = (from.to_date..to.to_date).to_a
      count = ->(&block) { days.map { |day| rows.fetch(day, []).count(&block) } }
      {
        labels: days.map { |day| day.strftime('%d/%m') },
        sent: count.call { |row| row[1] },
        read: count.call { |row| row[2] },
        failed: count.call { |row| %w[failed expired].include?(row[3]) }
      }
    end

    private

    def counts(relation)
      COUNTS.keys.zip(relation.pick(*COUNTS.values.map { |sql| Arel.sql(sql) })).to_h
    end
  end
end
