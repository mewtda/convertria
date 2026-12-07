module Flows
  class AdvanceJob < ApplicationJob
    queue_as :default

    def perform(run_id)
      run = FlowRun.find_by(id: run_id)
      Flows::Runner.new(run).advance! if run
    end
  end
end
