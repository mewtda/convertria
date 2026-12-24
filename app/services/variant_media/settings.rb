module VariantMedia
  # Configurações dos dois módulos, com os padrões. Ficam no metafield da loja, onde o tema lê.
  module Settings
    IMAGES_KEY = 'imagens_variacao_config'.freeze
    IMAGES = { 'ativo' => true, 'ocultar_sem_atribuicao' => false }.freeze

    COLLECTION_KEY = 'variantes_colecao'.freeze
    # Como o card aparece: vale para a loja toda ou, em por_colecao, só para uma coleção.
    CARD = { 'modo' => 'separados', 'dividir_por' => 'nome', 'opcoes' => ['Cor'], 'misturar' => false, 'foto_produto' => true,
             'titulo' => 'produto_variante', 'preco' => 'normal',
             'ocultar_esgotados' => true, 'ocultar_zerados' => false, 'ocultar_sem_foto' => false }.freeze
    COLLECTION = { 'ativo' => true, **CARD, 'texto_a_partir' => 'A partir de', 'busca' => false, 'todos_produtos' => true, 'home' => false,
                   'carregar' => 'tema', 'colecoes_desligadas' => [], 'por_colecao' => {} }.freeze
    CHOICES = { 'modo' => %w[separados unico], 'dividir_por' => %w[nome opcao1 opcao2 opcoes12 todas],
                'titulo' => %w[produto_variante variante_produto produto variante], 'preco' => %w[normal a_partir faixa],
                'carregar' => %w[tema paginas botao rolagem] }.freeze
    TEXT_LIMIT = 40

    # Junta o que veio da tela ao que já estava salvo, só com as chaves conhecidas e no tipo do padrão.
    def self.merge(defaults, saved, changes = {})
      incoming = saved.to_h.stringify_keys.merge(changes.to_h.stringify_keys)
      defaults.to_h { |key, default| [key, cast(key, default, incoming.fetch(key, default))] }
    end

    def self.cast(key, default, value)
      case default
      when Array then Array(value).map { |v| v.to_s.strip }.compact_blank.uniq
      when Hash then value.to_h.to_h { |handle, card| [handle.to_s, merge(CARD, card)] }
      when String then CHOICES.key?(key) ? value.presence_in(CHOICES[key]) || default : value.to_s.strip.first(TEXT_LIMIT).presence || default
      else ActiveModel::Type::Boolean.new.cast(value) || false
      end
    end
    private_class_method :cast

    # Dividir pelo nome da opção sem dizer o nome não separa nada.
    def self.missing_option?(settings)
      [settings, *settings['por_colecao'].values].any? { |card| card['dividir_por'] == 'nome' && card['opcoes'].empty? }
    end
  end
end
