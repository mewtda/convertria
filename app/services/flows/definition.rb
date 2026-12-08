module Flows
  # A árvore de passos de um funil, guardada em Flow#definition:
  #   { "start" => "s1", "steps" => { "s1" => { "type" => "delay", "amount" => 10, "unit" => "days", "next" => "s2" }, ... } }
  # Passos: delay (esperar), email, whatsapp, split (divisão condicional) e trigger_split (divisão pelo carrinho).
  # As divisões têm "yes"/"no" no lugar de "next". null = fim do caminho.
  class Definition
    TYPES = %w[delay email whatsapp split trigger_split].freeze
    SEND_TYPES = %w[email whatsapp].freeze
    SPLIT_TYPES = %w[split trigger_split].freeze
    UNITS = { 'minutes' => 'minuto', 'hours' => 'hora', 'days' => 'dia' }.freeze
    MAX_DELAY = 365
    CONDITIONS = {
      'purchased_since_entry' => 'Comprou desde que entrou no funil',
      'opened_email' => 'Abriu algum e-mail deste funil',
      'clicked_email' => 'Clicou em algum e-mail deste funil',
      'in_segment' => 'Está no segmento',
      'cart_total_gte' => 'Valor do carrinho é pelo menos',
      'cart_has_product' => 'Carrinho tem o produto'
    }.freeze
    CART_CONDITIONS = %w[cart_total_gte cart_has_product].freeze

    STEP_KEYS = %w[type amount unit next yes no email_template_id whatsapp_template_id coupon_code].freeze
    CONDITION_KEYS = %w[kind segment_id value].freeze
    DIRECTIONS = %w[TB LR].freeze
    NOTE_COLORS = %w[yellow blue green pink purple gray].freeze
    MAX_NOTES = 100
    MAX_NOTE_TEXT = 2000
    MAX_COORD = 100_000

    # Guarda só as chaves conhecidas (o editor manda a árvore inteira em JSON).
    def self.sanitize(raw)
      raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
      raw = raw.deep_stringify_keys
      steps = raw['steps'].is_a?(Hash) ? raw['steps'] : {}
      clean = steps.first(200).to_h do |id, step|
        step = step.to_h.slice(*STEP_KEYS, 'condition')
        step['condition'] = step['condition'].to_h.slice(*CONDITION_KEYS) if step.key?('condition')
        [id.to_s.first(40), step]
      end
      layout = sanitize_layout(raw['layout'])
      notes = sanitize_notes(raw['notes'])
      return {} if clean.empty? && raw['start'].blank? && layout.nil? && notes.empty?

      result = { 'start' => raw['start'].to_s.presence, 'steps' => clean }
      removed = sanitize_removed(raw['removed'])
      result['removed'] = removed if removed.any?
      result['layout'] = layout if layout
      result['notes'] = notes if notes.any?
      result
    end

    # Só desenho do quadro (o motor ignora): direção (TB vertical, LR horizontal) e quanto cada caixa foi arrastada
    # em relação à posição automática.
    def self.sanitize_layout(raw)
      return nil unless raw.is_a?(Hash)

      offsets = raw['offsets'].is_a?(Hash) ? raw['offsets'] : {}
      offsets = offsets.select { |_id, point| point.is_a?(Hash) }.first(300).to_h do |id, point|
        [id.to_s.first(60), { 'x' => coord(point['x']), 'y' => coord(point['y']) }]
      end
      { 'direction' => DIRECTIONS.include?(raw['direction']) ? raw['direction'] : 'TB', 'offsets' => offsets }
    end

    # Notas (comentários) soltas no quadro.
    def self.sanitize_notes(raw)
      return [] unless raw.is_a?(Array)

      raw.select { |note| note.is_a?(Hash) }.first(MAX_NOTES).map do |note|
        {
          'id' => note['id'].to_s.first(40).presence || SecureRandom.hex(4),
          'x' => coord(note['x']), 'y' => coord(note['y']),
          'width' => coord(note['width'] || 240).clamp(120, 1200), 'height' => coord(note['height'] || 140).clamp(60, 1200),
          'text' => note['text'].to_s.first(MAX_NOTE_TEXT),
          'color' => NOTE_COLORS.include?(note['color']) ? note['color'] : 'yellow'
        }
      end
    end

    def self.coord(value) = value.to_f.round.clamp(-MAX_COORD, MAX_COORD)

    # Passos apagados no editor: { id apagado => id que assumiu o lugar (ou nil = fim) }, para quem estava parado neles.
    def self.sanitize_removed(raw)
      return {} unless raw.is_a?(Hash)

      raw.select { |_id, to| to.nil? || to.is_a?(String) }.first(500).to_h { |id, to| [id.to_s.first(40), to&.first(40)] }
    end

    def initialize(raw)
      raw = raw.to_h.deep_stringify_keys
      @start = raw['start'].presence
      @steps = raw['steps'].is_a?(Hash) ? raw['steps'] : {}
      @removed = raw['removed'].is_a?(Hash) ? raw['removed'] : {}
    end

    attr_reader :start, :steps

    # Para onde vai quem estava num passo apagado: [true, id] (id nil = fim) ou [false, nil] se não há registro.
    def resolve_removed(id)
      10.times do
        return [true, id] if id.nil? || steps.key?(id)
        return [false, nil] unless @removed.key?(id)

        id = @removed[id]
      end
      [false, nil]
    end

    def step(id) = id && steps[id.to_s]
    def empty? = steps.empty?
    def sends = steps.select { |_id, step| SEND_TYPES.include?(step['type']) }

    def next_ids(step)
      ids = SPLIT_TYPES.include?(step['type']) ? [step['yes'], step['no']] : [step['next']]
      ids.compact_blank
    end

    # [{ step_id:, message: }]. strict: o que é preciso para ligar (modelos escolhidos, ao menos um envio).
    def errors(client, trigger_type:, strict:)
      return [] if empty? && !strict

      list = structure_errors
      steps.each { |id, step| list.concat(step_errors(id, step, client, trigger_type, strict)) }
      list << { step_id: nil, message: 'Adicione pelo menos um e-mail ou WhatsApp' } if strict && sends.empty?
      list.uniq
    end

    private

    def structure_errors
      list = []
      list << { step_id: nil, message: 'O funil não tem passo inicial' } unless step(start)
      if steps.values.any? { |step| next_ids(step).any? { |id| !steps.key?(id.to_s) } }
        list << { step_id: nil, message: 'Um passo aponta para outro que não existe' }
      end
      list << { step_id: nil, message: 'O funil tem um caminho que volta para um passo anterior' } if cycle?
      list
    end

    def cycle?
      state = {}
      visit = lambda do |id|
        return false unless steps.key?(id)
        return true if state[id] == :visiting
        return false if state[id] == :done

        state[id] = :visiting
        found = next_ids(steps[id]).any? { |next_id| visit.call(next_id.to_s) }
        state[id] = :done
        found
      end
      steps.keys.any? { |id| visit.call(id) }
    end

    def step_errors(id, step, client, trigger_type, strict)
      case step['type']
      when 'delay' then delay_errors(id, step)
      when 'email' then strict ? email_errors(id, step, client) : []
      when 'whatsapp' then strict ? whatsapp_errors(id, step, client) : []
      when 'split', 'trigger_split' then split_errors(id, step, client, trigger_type, strict)
      else [{ step_id: id, message: 'Tipo de passo desconhecido' }]
      end
    end

    def delay_errors(id, step)
      errors = []
      errors << { step_id: id, message: 'A espera precisa ser de 1 a 365' } unless (1..MAX_DELAY).cover?(step['amount'].to_i)
      errors << { step_id: id, message: 'Escolha minutos, horas ou dias' } unless UNITS.key?(step['unit'])
      errors
    end

    def email_errors(id, step, client)
      return [] if client.email_templates.exists?(id: step['email_template_id'])

      [{ step_id: id, message: 'Escolha o modelo de e-mail' }]
    end

    def whatsapp_errors(id, step, client)
      template = client.whatsapp_templates.find_by(id: step['whatsapp_template_id'])
      return [{ step_id: id, message: 'Escolha o modelo de WhatsApp' }] unless template
      return [{ step_id: id, message: "O modelo \"#{template.label}\" não está aprovado pela Meta" }] unless template.approved?
      if template.copy_code_button_index && step['coupon_code'].blank?
        return [{ step_id: id, message: "O modelo \"#{template.label}\" tem o botão Copiar código: preencha o cupom" }]
      end

      []
    end

    def split_errors(id, step, client, trigger_type, strict)
      condition = step['condition'].to_h
      kind = condition['kind']
      cart = step['type'] == 'trigger_split'
      if cart && trigger_type != 'checkout_abandoned'
        return [{ step_id: id, message: 'A divisão pelo carrinho só funciona no gatilho de checkout abandonado' }]
      end
      return [] unless strict

      valid_kinds = cart ? CART_CONDITIONS : CONDITIONS.keys - CART_CONDITIONS
      return [{ step_id: id, message: 'Escolha a condição da divisão' }] unless valid_kinds.include?(kind)

      case kind
      when 'in_segment'
        client.segments.exists?(id: condition['segment_id']) ? [] : [{ step_id: id, message: 'Escolha o segmento da divisão' }]
      when 'cart_total_gte'
        condition['value'].to_s.tr(',', '.').to_d.positive? ? [] : [{ step_id: id, message: 'Informe o valor do carrinho' }]
      when 'cart_has_product'
        condition['value'].present? ? [] : [{ step_id: id, message: 'Informe o produto' }]
      else []
      end
    end
  end
end
