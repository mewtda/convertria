module VariantMedia
  # Quais fotos cada valor da opção (cada cor) mostra. Monta o JSON do metafield a partir da tela ou sozinho,
  # pela ordem das fotos, pelo nome delas ou pelo SKU.
  class Assignment
    COLOR_NAMES = %w[cor cores color colour].freeze
    METHODS = %w[automatico nomes sku ordem].freeze

    class Invalid < StandardError; end

    # A opção que troca as fotos: "Cor" quando existe; senão nil (quem chama decide).
    def self.color_option(product)
      product[:options].find { |o| COLOR_NAMES.include?(normalize(o[:name])) }
    end

    def self.normalize(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, ' ').strip

    # Só entra o que existe no produto: valores da opção e ids das fotos dele, na ordem escolhida.
    # A opção principal (a cor) agrupa a galeria; as outras (tamanho, estampa) só filtram as fotos dela.
    def self.build(product, option_name:, values:, others: {})
      clean = lambda do |name, chosen|
        option = product[:options].find { |o| o[:name] == name } or raise Invalid, 'Esta opção não existe mais no produto. Recarregue a página.'
        option[:values].index_with { |v| Array(chosen[v]).map(&:to_i).uniq & product[:media].pluck(:id) }.compact_blank
      end
      main = clean.call(option_name, values)
      filters = others.except(option_name).to_h { |name, chosen| [name, clean.call(name, chosen)] }.compact_blank
      { 'opcao' => option_name, 'valores' => main, 'outras' => filters.presence }.compact
    end

    def self.automatic(product, method:, option: color_option(product))
      raise Invalid, 'sem opção de cor' unless option
      raise Invalid, 'só tem uma cor' if option[:values].size < 2

      values = find_photos(product, option, method)
      { 'opcao' => option[:name], 'valores' => option[:values].index_with { |v| values[v] }.compact_blank }
    end

    # Automático: o jeito mais certeiro que servir para o produto.
    def self.find_photos(product, option, method)
      case method
      when 'nomes' then by_name(product, option)
      when 'sku' then by_sku(product, option)
      when 'ordem' then by_order(product, option)
      else
        begin
          by_name(product, option)
        rescue Invalid
          begin
            by_sku(product, option)
          rescue Invalid
            by_order(product, option)
          end
        end
      end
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
      by_text(product, option, option[:values].map { |v| [v, normalize(v)] }, 'nome')
    end

    # O SKU de qualquer variante da cor no texto alternativo ou no nome do arquivo.
    def self.by_sku(product, option)
      by_text(product, option, product[:variants].map { |v| [v[:options][option[:name]], normalize(v[:sku])] }, 'SKU')
    end

    def self.by_text(product, option, names, what)
      names = names.reject { |_, n| n.empty? }.sort_by { |_, n| -n.size }
      groups = product[:media].each_with_object(Hash.new { |h, k| h[k] = [] }) do |media, found|
        text = " #{normalize("#{media[:alt]} #{File.basename(media[:url].to_s.split('?').first.to_s, '.*')}")} "
        value = names.find { |_, name| text.include?(" #{name} ") }&.first
        found[value] << media[:id] if value
      end
      missing = option[:values].reject { |v| groups.key?(v) }
      raise Invalid, "nenhuma foto com o #{what} de #{missing.to_sentence}" if missing.any?

      groups
    end

    private_class_method :find_photos, :by_order, :by_name, :by_sku, :by_text
  end
end
