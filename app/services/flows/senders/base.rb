module Flows
  module Senders
    # Base dos envios de um passo do funil. deliver devolve :sent, :failed, :blocked, :skipped ou [:retry, Time]
    # (falha temporária: a run espera até Time e tenta o mesmo passo de novo, sem registrar nada).
    # Cada resultado final vira uma FlowDelivery, única por (run, passo): se já existe, não envia de novo.
    class Base
      def initialize(run, step_id)
        @run = run
        @step_id = step_id.to_s
        @flow = run.flow
        @client = run.client
        @step = @flow.parsed_definition.step(step_id) || {}
      end

      def deliver
        return :sent if run.deliveries.exists?(step_id:)

        perform
      end

      private

      attr_reader :run, :step_id, :flow, :client, :step

      def record(status, **attrs)
        run.deliveries.create!(flow:, client:, step_id:, channel:, status:, email: run.email, phone: run.phone,
                               sent_at: (Time.current if status == :sent), **attrs)
        status
      rescue ActiveRecord::RecordNotUnique
        :sent
      end

      def checkout = run.abandoned_checkout
      def cart_link = checkout && "#{client.cart_link_base}#{checkout.slug}"
      def next_morning(from = Time.current) = from.in_time_zone.tomorrow.beginning_of_day.change(hour: 8)
    end
  end
end
