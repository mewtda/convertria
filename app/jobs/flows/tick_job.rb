module Flows
  # Roda a cada minuto: acorda as pessoas dos funis ativos cuja espera já acabou.
  class TickJob < ApplicationJob
    queue_as :default

    def perform
      FlowRun.due.joins(:flow).merge(Flow.live).limit(5000).pluck(:id).each { |id| AdvanceJob.perform_later(id) }
    end
  end
end
