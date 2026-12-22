module VariantMedia
  # Configurações dos dois módulos, com os padrões. Ficam no metafield da loja, onde o tema lê.
  module Settings
    IMAGES_KEY = 'imagens_variacao_config'.freeze
    IMAGES = { 'ativo' => true, 'ocultar_sem_atribuicao' => false }.freeze

    COLLECTION_KEY = 'variantes_colecao'.freeze
    COLLECTION = { 'ativo' => true, 'opcoes' => ['Cor'], 'titulo_com_cor' => true, 'ocultar_esgotados' => true,
                   'ocultar_sem_foto' => false, 'misturar' => false, 'colecoes_desligadas' => [] }.freeze

    # Junta o que veio da tela ao que já estava salvo, só com as chaves conhecidas e no tipo do padrão.
    def self.merge(defaults, saved, changes = {})
      incoming = saved.to_h.stringify_keys.merge(changes.to_h.stringify_keys)
      defaults.to_h do |key, default|
        value = incoming.fetch(key, default)
        [key, default.is_a?(Array) ? Array(value).map { |v| v.to_s.strip }.compact_blank.uniq : ActiveModel::Type::Boolean.new.cast(value) || false]
      end
    end
  end
end
