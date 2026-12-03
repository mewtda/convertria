module Whatsapp
  module Cloud
    # Lê os componentes de um modelo vindo da Meta e devolve os campos do WhatsappTemplate, mais o motivo
    # quando o painel não consegue enviá-lo (o envio só preenche {{1}} do corpo com o primeiro nome).
    # Guarda a posição do botão de link e a do botão "Copiar código": o envio informa à Meta o índice de cada
    # botão que leva parâmetro, e o de link deixa de ser o primeiro quando o "Copiar código" vem antes.
    class TemplateComponents
      EXTRA_VARIABLES = 'Usa variáveis além de {{1}}; o painel só preenche o primeiro nome'.freeze
      BUTTON_VARIABLE = 'Botão com variável; o painel ainda não preenche o link'.freeze

      def initialize(data)
        @data = data
        @components = Array(data['components'])
      end

      def to_h
        body = component('BODY') || {}
        header = component('HEADER')
        footer = component('FOOTER')
        url_button = buttons.find { |button| button['type'] == 'URL' }
        {
          body: body['text'].to_s,
          body_example: Array(body.dig('example', 'body_text', 0)).first,
          header_text: (header['text'] if header && header['format'] == 'TEXT'),
          footer: footer&.dig('text'),
          button_text: url_button&.dig('text')&.first(25),
          button_url: url_button&.dig('url'),
          **button_indexes,
          unsupported_reason: unsupported_reason(body, header)
        }
      end

      private

      def component(type) = @components.find { |item| item['type'] == type }

      def button_indexes
        { url_button_index: buttons.index { |button| button['type'] == 'URL' },
          copy_code_button_index: buttons.index { |button| button['type'] == 'COPY_CODE' } }
      end

      def buttons = Array(component('BUTTONS')&.dig('buttons'))

      def unsupported_reason(body, header)
        return 'Modelo de autenticação (código de acesso)' if @data['category'] == 'AUTHENTICATION'
        return 'Usa variáveis com nome; o painel só preenche {{1}} com o primeiro nome' if @data['parameter_format'] == 'NAMED'
        if header && header['format'] != 'TEXT'
          kind = { 'IMAGE' => 'imagem', 'VIDEO' => 'vídeo', 'DOCUMENT' => 'documento', 'LOCATION' => 'localização' }
                 .fetch(header['format'], header['format'].to_s.downcase)
          return "Cabeçalho com #{kind}; o painel ainda não envia mídia"
        end
        return 'Cabeçalho com variável; o painel só preenche o nome no corpo' if header && variables(header['text']).any?

        extra = variables(body['text']) - ['1']
        return EXTRA_VARIABLES if extra.any?
        return BUTTON_VARIABLE if buttons.any? { |button| variables(button['url']).any? }
        return 'Botão Copiar código; só a recuperação de carrinho preenche o cupom' if buttons.any? { |button| button['type'] == 'COPY_CODE' }

        nil
      end

      def variables(text) = text.to_s.scan(/\{\{\s*(\w+)\s*\}\}/).flatten
    end
  end
end
