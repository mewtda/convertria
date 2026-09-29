module BuscaFrete
  class CustomPlan < ApplicationRecord
    STATUSES = %w[offered accepted cancelled].freeze

    belongs_to :client

    validates :quota_limit, numericality: { only_integer: true, greater_than: 0 }
    validates :price_usd, numericality: { greater_than: 0 }
    validates :status, inclusion: { in: STATUSES }

    def subscription_name = "#{Plans::CUSTOM_PREFIX}#{id}"
  end
end
