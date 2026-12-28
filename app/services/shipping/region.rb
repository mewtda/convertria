module Shipping
  # Região do Brasil pelo começo do CEP.
  module Region
    NAMES = { 'todas' => 'Todo o Brasil', 'sudeste' => 'Sudeste', 'sul' => 'Sul', 'centro_oeste' => 'Centro-Oeste',
              'nordeste' => 'Nordeste', 'norte' => 'Norte' }.freeze
    # Faixas dos três primeiros dígitos, na divisão dos Correios.
    RANGES = { 0..399 => 'sudeste', 400..659 => 'nordeste', 660..699 => 'norte', 700..767 => 'centro_oeste', 768..769 => 'norte',
               770..779 => 'norte', 780..788 => 'centro_oeste', 789..789 => 'norte', 790..799 => 'centro_oeste', 800..999 => 'sul' }.freeze

    def self.for(cep) = RANGES.find { |range, _| range.cover?(cep.to_s.first(3).to_i) }&.last
  end
end
