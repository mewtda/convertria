module SizeCharts
  # Cria as tabelas padrão de uma loja (o "importar tabelas" do painel e da tarefa size_charts:import).
  # Usa os tamanhos que a loja realmente vende (opções das variações sincronizadas) e as faixas de medidas
  # do corpo da tabela brasileira feminina por numeração. São um ponto de partida: a loja deve conferir
  # com a modelagem dela no painel. Tabela que já existe com o mesmo nome não é tocada.
  class DefaultTables
    # Numeração → busto, cintura, quadril (cm, medidas do corpo).
    BR_FEMININO = {
      34 => [[80, 84], [62, 66], [88, 92]], 36 => [[84, 88], [66, 70], [92, 96]], 38 => [[88, 92], [70, 74], [96, 100]],
      40 => [[92, 96], [74, 78], [100, 104]], 42 => [[96, 100], [78, 82], [104, 108]], 44 => [[100, 104], [82, 86], [108, 112]],
      46 => [[104, 110], [86, 92], [112, 118]], 48 => [[110, 116], [92, 98], [118, 124]], 50 => [[116, 122], [98, 104], [124, 130]]
    }.freeze
    LETTERS = { 'PP' => [34], 'P' => [36], 'M' => [38, 40], 'G' => [42], 'GG' => [44], 'XG' => [46], 'EG' => [46],
                'XGG' => [48], 'EGG' => [48] }.freeze
    GROUPS = [
      { name: 'Vestidos, blusas e conjuntos', measures: %w[busto cintura quadril],
        types: %w[Vestido Blusa Regata Camisa Cropped Top T-Shirt Corselet Macacão Conjunto Kimono Bolero Trio Body] },
      { name: 'Calças, saias e shorts', measures: %w[cintura quadril], types: %w[Calça Saia Short Shorts Bermuda] },
      { name: 'Casacos e jaquetas', measures: %w[busto cintura quadril],
        types: ['Jaqueta', 'Moletom', 'Blazer', 'Trench Coat', 'Colete', 'Casaco', 'Tricô'] }
    ].freeze
    SIZE_LABEL = %r{\A(?:(PP|P|M|G|GG|XG|EG|XGG|EGG)(?:\s*/\s*(\d{2})(?:\s*-\s*(\d{2}))?)?|(\d{2})(?:\s*-\s*(\d{2}))?)\z}i

    def initialize(client)
      @client = client
    end

    def call
      sizes = store_sizes
      sizes = %w[PP P M G GG] if sizes.empty?
      GROUPS.filter_map do |group|
        next if @client.size_charts.exists?(name: group[:name])

        rows = sizes.filter_map { |size| row_for(size, group[:measures]) }
        next if rows.empty?

        @client.size_charts.create!(name: group[:name], gender: 'feminino', measures: group[:measures], rows:,
                                    product_types: group[:types])
      end
    end

    # Tamanhos das variações da loja, na ordem da numeração ("P/36", "M/38-40", "G/42"...).
    def store_sizes
      values = Product.where(client_id: @client.id).pluck(:option1, :option2, :option3).flatten.compact.map(&:strip)
      values.select { |v| v.match?(SIZE_LABEL) }.tally.select { |_, count| count >= 2 }.keys
            .sort_by { |label| numbers_for(label).first || 0 }
    end

    def row_for(label, measures)
      numbers = numbers_for(label)
      return if numbers.empty?

      ranges = numbers.filter_map { |n| BR_FEMININO[n] || BR_FEMININO[BR_FEMININO.keys.min_by { |k| (k - n).abs }] }
      values = measures.to_h do |m|
        index = %w[busto cintura quadril].index(m)
        [m, [ranges.map { |r| r[index].first }.min, ranges.map { |r| r[index].last }.max]]
      end
      { 'size' => label, 'values' => values }
    end

    def numbers_for(label)
      match = label.to_s.strip.match(SIZE_LABEL)
      return [] unless match

      letters, from, to, plain_from, plain_to = match.captures
      first = (from || plain_from)&.to_i
      last = (to || plain_to)&.to_i
      return (first..(last || first)).step(2).to_a if first

      LETTERS.fetch(letters.to_s.upcase, [])
    end
  end
end
