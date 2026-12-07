module Flows
  # Gatilho "Abandonou o checkout": checkouts não concluídos, criados depois da ativação do funil e há pelo menos
  # `wait_minutes`, e no máximo MAX_AGE além dessa espera (carrinho velho não entra, nem ao religar um funil
  # pausado há muito tempo; e quem ficou de fora não é reavaliado para sempre). Cada checkout entra uma vez só.
  class CheckoutTrigger
    MAX_AGE = 24.hours
    def initialize(flow)
      @flow = flow
    end

    def call
      candidates.find_each { |checkout| Flows::Enroll.call(flow, checkout:) }
    end

    private

    attr_reader :flow

    def oldest = [flow.activated_at, (flow.wait_minutes.minutes + MAX_AGE).ago].max

    def candidates
      flow.client.abandoned_checkouts.not_recovered
          .where(checkout_created_at: oldest..flow.wait_minutes.minutes.ago)
          .where("COALESCE(email, '') <> '' OR COALESCE(phone, '') <> ''")
          .where.not(id: flow.runs.where.not(abandoned_checkout_id: nil).select(:abandoned_checkout_id))
    end
  end
end
