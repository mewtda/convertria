module VariantMedia
  # Configurações dos dois módulos, com os padrões. Ficam no metafield da loja, onde o tema lê.
  module Settings
    IMAGES_KEY = 'imagens_variacao_config'.freeze
    HISTORY_KEY = 'imagens_variacao_historico'.freeze
    # As amostras (as bolinhas ou fotos para escolher a cor) começam desligadas: sem elas, valem as do tema.
    IMAGES = { 'ativo' => true, 'ocultar_sem_atribuicao' => false, 'repetir_foto' => true, 'vitrines' => true, 'compra_rapida' => true,
               'amostras' => false, 'amostras_opcoes' => ['Cor'], 'amostras_produto' => true, 'amostras_cards' => true,
               'amostras_nao_configurados' => true, 'amostras_esgotadas' => 'riscar', 'botoes_esgotados' => 'riscar',
               'fonte' => 'variante', 'formato' => 'circulo', 'tamanho' => 'm', 'tamanho_card' => 'pp', 'borda' => 'anel', 'linha' => 'quebra',
               'rotulo' => false, 'preco_amostra' => false, 'dica' => true, 'cores' => {} }.freeze

    COLLECTION_KEY = 'variantes_colecao'.freeze
    # Como o card aparece: vale para a loja toda ou, em por_colecao, só para uma coleção.
    CARD = { 'modo' => 'separados', 'dividir_por' => 'nome', 'opcoes' => ['Cor'], 'misturar' => false, 'foto_produto' => true,
             'titulo' => 'produto_variante', 'preco' => 'normal',
             'ocultar_esgotados' => true, 'ocultar_zerados' => false, 'ocultar_sem_foto' => false }.freeze
    COLLECTION = { 'ativo' => true, **CARD, 'texto_a_partir' => 'A partir de', 'busca' => false, 'todos_produtos' => true, 'home' => false,
                   'carregar' => 'tema', 'colecoes_desligadas' => [], 'por_colecao' => {} }.freeze
    CHOICES = { 'modo' => %w[separados unico], 'dividir_por' => %w[nome opcao1 opcao2 opcoes12 todas],
                'titulo' => %w[produto_variante variante_produto produto variante], 'preco' => %w[normal a_partir faixa],
                'carregar' => %w[tema paginas botao rolagem],
                'amostras_esgotadas' => %w[mostrar riscar esconder], 'botoes_esgotados' => %w[riscar esconder],
                'fonte' => %w[variante primeira cor], 'formato' => %w[circulo arredondado quadrado retrato pilula],
                'tamanho' => %w[pp p m g gg], 'tamanho_card' => %w[pp p m g gg], 'borda' => %w[nenhuma fina marcada anel],
                'linha' => %w[quebra rolagem] }.freeze
    HEX = /\A#\h{6}\z/
    TEXT_LIMIT = 40

    # Junta o que veio da tela ao que já estava salvo, só com as chaves conhecidas e no tipo do padrão.
    def self.merge(defaults, saved, changes = {})
      incoming = saved.to_h.stringify_keys.merge(changes.to_h.stringify_keys)
      defaults.to_h { |key, default| [key, cast(key, default, incoming.fetch(key, default))] }
    end

    def self.cast(key, default, value)
      case default
      when Array then Array(value).map { |v| v.to_s.strip }.compact_blank.uniq
      when Hash then key == 'cores' ? colors(value.to_h) : value.to_h.to_h { |handle, card| [handle.to_s, merge(CARD, card)] }
      when String then CHOICES.key?(key) ? value.presence_in(CHOICES[key]) || default : value.to_s.strip.first(TEXT_LIMIT).presence || default
      else ActiveModel::Type::Boolean.new.cast(value) || false
      end
    end

    # Nome da cor em minúsculas => cor; o tema procura pelo nome assim.
    def self.colors(value)
      value.to_h { |name, hex| [name.to_s.strip.downcase, hex.to_s.downcase] }.select { |name, hex| name.present? && hex.match?(HEX) }
    end
    private_class_method :cast, :colors

    # Dividir pelo nome da opção sem dizer o nome não separa nada.
    def self.missing_option?(settings)
      [settings, *settings['por_colecao'].values].any? { |card| card['dividir_por'] == 'nome' && card['opcoes'].empty? }
    end
  end
end
