module BuscaFrete
  class QuoteAttempt < ApplicationRecord
    OUTCOMES = %w[success no_options all_providers_failed invalid_cep invalid_request
                  quota_exceeded inactive rate_limited cache_hit error].freeze
    COUNTED_OUTCOMES = %w[success no_options].freeze
    ORIGINS = %w[product cart drawer].freeze

    belongs_to :client
    has_many :provider_results, class_name: 'BuscaFrete::QuoteAttemptProvider', dependent: :delete_all

    validates :outcome, inclusion: { in: OUTCOMES }
    validates :origin, inclusion: { in: ORIGINS }

    scope :recent, -> { order(created_at: :desc) }
  end
end
