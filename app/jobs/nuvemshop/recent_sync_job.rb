module Nuvemshop
  # De hora em hora: o que mudou em cada loja Nuvemshop, caso algum webhook tenha se perdido.
  class RecentSyncJob < ApplicationJob
    queue_as :default

    def perform
      Client.where(active: true).where.not(nuvemshop_store_id: nil).find_each do |client|
        SyncJob.perform_later(client.id) if client.nuvemshop_configured?
      end
    end
  end
end
