module BuscaFrete
  class Setting < ApplicationRecord
    DISPLAY_MODES = %w[all cheapest fastest cheapest_and_fastest].freeze
    DELIVERY_FORMATS = %w[days date].freeze
    HEX_COLOR = /\A#\h{6}\z/

    belongs_to :client

    before_validation :normalize_origin_cep

    validates :display_mode, inclusion: { in: DISPLAY_MODES }
    validates :delivery_format, inclusion: { in: DELIVERY_FORMATS }
    validates :origin_cep, format: { with: /\A\d{8}\z/, message: 'deve ter 8 dígitos' }, allow_blank: true
    validates :extra_days, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 60 }
    validates :extra_price_fixed, numericality: true
    validates :extra_price_percent, numericality: { greater_than_or_equal_to: -100, less_than_or_equal_to: 500 }
    validates :free_shipping_threshold, numericality: { greater_than: 0 }, allow_nil: true
    validates :default_weight_kg, :default_length_cm, :default_width_cm, :default_height_cm,
              numericality: { greater_than: 0 }
    validates :drawer_primary_color, :drawer_text_color, format: { with: HEX_COLOR }
    validates :drawer_border_radius, numericality: { only_integer: true, in: 0..32 }

    private

    def normalize_origin_cep
      self.origin_cep = origin_cep.to_s.gsub(/\D/, '').presence
    end
  end
end
