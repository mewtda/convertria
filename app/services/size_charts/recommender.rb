module SizeCharts
  # Recomenda o tamanho de uma tabela de medidas para quem preencheu o provador da loja.
  #
  # Sem as medidas da pessoa, estima busto, cintura e quadril (cm) a partir de altura, peso (IMC), idade e do
  # formato do abdômen e do quadril (1 = baixo/reto … 5 = volumoso/largo). É uma estimativa, como a dos
  # provadores de mercado: o resultado diz "poderia ser o seu tamanho", não garante. Quem informa as próprias
  # medidas ("Sei minhas medidas") tem elas usadas direto.
  #
  # Caimento (1 = muito justo … 5 = muito folgado) soma uma folga às medidas antes de comparar: quem gosta
  # folgado tende ao tamanho de cima. O tamanho escolhido é o que fica mais perto das faixas da tabela.
  class Recommender
    WEIGHTS = { 'busto' => 1.0, 'cintura' => 1.2, 'quadril' => 1.2 }.freeze
    EASE_PER_STEP = 2.0
    Result = Struct.new(:size, :body, :fit, :edge, keyword_init: true)

    # only: tamanhos que o produto vende (os outros da tabela ficam de fora da recomendação).
    def initialize(chart, height: nil, weight: nil, age: nil, abdomen: 3, hip: 3, fit: 3, known: {}, only: nil)
      @chart = chart
      @rows = only.present? ? chart.rows.select { |r| Array(only).include?(r['size']) } : chart.rows
      @rows = chart.rows if @rows.empty?
      @height = height.to_f
      @weight = weight.to_f
      @age = age.to_i
      @abdomen = clamp(abdomen)
      @hip = clamp(hip)
      @fit = clamp(fit)
      @known = known.to_h.transform_keys(&:to_s).transform_values(&:to_f).select { |k, v| WEIGHTS.key?(k) && v.positive? }
    end

    def valid?
      @known.size >= 2 || (@height.between?(120, 220) && @weight.between?(30, 250))
    end

    def call
      return unless valid?

      body = estimate.merge(@known)
      measures = @chart.measures & body.keys
      return if measures.empty? || @rows.empty?

      ease = (@fit - 3) * EASE_PER_STEP
      scored = @rows.each_with_index.map do |row, index|
        score = measures.sum { |m| WEIGHTS.fetch(m, 1.0) * distance(body[m] + ease, row.dig('values', m)) }
        [score, index, row]
      end
      best = scored.min_by { |score, index, _| [score.round(2), @fit > 3 ? -index : index] }
      row = best.last
      Result.new(size: row['size'], body: body.slice(*measures).transform_values { |v| v.round }, fit: fit_for(row, body, measures),
                 edge: edge_for(best[1], measures, body, ease))
    end

    private

    def clamp(value) = value.to_i.clamp(1, 5)

    def bmi = @weight / ((@height / 100.0)**2)

    # Regressões simples por IMC (adultos), com ajustes de idade, altura e do formato do corpo informado.
    def estimate
      return {} unless @height.positive? && @weight.positive?

      age = (@age.positive? ? @age : 30) - 30
      frame = (@height - (@chart.gender == 'masculino' ? 175 : 165)) * 0.12
      abdomen = (@abdomen - 3) * 3.0
      hip = (@hip - 3) * 3.0
      if @chart.gender == 'masculino'
        { 'busto' => 1.65 * bmi + 58 + frame, 'cintura' => 2.3 * bmi + 30 + 0.12 * age + abdomen,
          'quadril' => 1.3 * bmi + 68 + frame + hip }
      else
        { 'busto' => 1.55 * bmi + 54 + frame, 'cintura' => 2.0 * bmi + 23 + 0.15 * age + abdomen,
          'quadril' => 1.6 * bmi + 61 + frame + hip }
      end
    end

    def distance(value, range)
      return 0.0 if range.blank?

      low, high = range
      return low - value if value < low
      return value - high if value > high

      0.0
    end

    # Como fica em cada medida, sem a folga do gosto: justo, ideal ou folgado.
    def fit_for(row, body, measures)
      measures.to_h do |m|
        low, high = row.dig('values', m)
        status = if low.nil? then 'ideal'
                 elsif body[m] > high + 1 then 'justo'
                 elsif body[m] < low - 1 then 'folgado'
                 else 'ideal'
                 end
        [m, status]
      end
    end

    # A pessoa passou do maior tamanho (above) ou ficou abaixo do menor (below) da tabela.
    def edge_for(index, measures, body, ease)
      row = @rows[index]
      if index == @rows.size - 1 && measures.any? { |m| (range = row.dig('values', m)) && body[m] + ease > range.last + 2 }
        'above'
      elsif index.zero? && measures.any? { |m| (range = row.dig('values', m)) && body[m] + ease < range.first - 2 }
        'below'
      end
    end
  end
end
