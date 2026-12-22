module VariantMedia
  # Quais fotos cada valor da opção (cada cor) mostra. Monta o JSON do metafield a partir da tela ou sozinho,
  # pela ordem das fotos ou pelo nome delas.
  class Assignment
    COLOR_NAMES = %w[cor cores color colour].freeze
    METHODS = %w[ordem nomes].freeze

    class Invalid < StandardError; end

    # A opção que troca as fotos: "Cor" quando existe; senão nil (quem chama decide).
    def self.color_option(product)
      product[:options].find { |o| COLOR_NAMES.include?(normalize(o[:name])) }
    end

    def self.normalize(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, ' ').strip

    # Só entra o que existe no produto: valores da opção e ids das fotos dele, na ordem escolhida.
    def self.build(product, option_name:, values:)
      option = product[:options].find { |o| o[:name] == option_name } or raise Invalid, 'Esta opção não existe mais no produto. Recarregue a página.'
      known = product[:media].pluck(:id)
      clean = option[:values].index_with { |v| Array(values[v]).map(&:to_i).uniq & known }.compact_blank
      { 'opcao' => option[:name], 'valores' => clean }
    end

    def self.automatic(product, method:, option: color_option(product))
      raise Invalid, 'sem opção de cor' unless option
      raise Invalid, 'só tem uma cor' if option[:values].size < 2

      values = method == 'nomes' ? by_name(product, option) : by_order(product, option)
      { 'opcao' => option[:name], 'valores' => option[:values].index_with { |v| values[v] }.compact_blank }
    end

    # A foto da variante abre o grupo da cor; as seguintes são dela até começar a próxima. Sem uma foto própria em
    # cada cor não dá para saber onde o grupo começa, então o produto fica para a pessoa resolver.
    def self.by_order(product, option)
      starts = {}
      option[:values].each do |value|
        media_id = product[:variants].find { |v| v[:options][option[:name]] == value && v[:media_id] }&.dig(:media_id)
        raise Invalid, "a cor #{value} não tem foto na variante" unless media_id
        raise Invalid, "as cores #{starts[media_id]} e #{value} usam a mesma foto" if starts.key?(media_id)

        starts[media_id] = value
      end

      current = nil
      product[:media].each_with_object(Hash.new { |h, k| h[k] = [] }) do |media, groups|
        current = starts[media[:id]] || current
        groups[current] << media[:id] if current
      end
    end

    # Texto alternativo ou nome do arquivo com o nome da cor. O nome mais longo ganha ("azul claro" antes de "azul").
    def self.by_name(product, option)
      names = option[:values].map { |v| [v, normalize(v)] }.reject { |_, n| n.empty? }.sort_by { |_, n| -n.size }
      groups = product[:media].each_with_object(Hash.new { |h, k| h[k] = [] }) do |media, found|
        text = " #{normalize("#{media[:alt]} #{File.basename(media[:url].to_s.split('?').first.to_s, '.*')}")} "
        value = names.find { |_, name| text.include?(" #{name} ") }&.first
        found[value] << media[:id] if value
      end
      missing = option[:values].reject { |v| groups.key?(v) }
      raise Invalid, "nenhuma foto com o nome #{missing.to_sentence}" if missing.any?

      groups
    end

    private_class_method :by_order, :by_name
  end
end
