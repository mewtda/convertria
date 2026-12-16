module CustomAutomations
  # Entrada de uma nota de transferência entre as filiais da Fernanda Farah no Tiny de destino, um passo por vez
  # (TinyEntryNote::STEPS):
  #   import     pesquisa cada item pelo código, cadastra só o que não existe mesmo e inclui a nota pelo XML, sem estoque.
  #              A rotina (EntryNoteSync) começa sozinha; produto parecido com outro código para tudo até alguém conferir.
  #   post_stock lança o estoque da nota no depósito padrão do destino. Por clique ou, com a chave "Lançar estoque
  #              automaticamente" ligada, logo depois da entrada que a própria rotina fez.
  # O Tiny copia a natureza da operação do XML (natOp).
  class EntryNote
    KIND = 'tiny_entry_notes'.freeze
    NATUREZA = 'Transferência de Produto Acabado entre filial'.freeze
    TIME_ZONE = 'America/Sao_Paulo'.freeze
    # Contas sem token salvo no cadastro usam o do ambiente (o mesmo das outras automações).
    TOKEN_ENVS = { PurchaseTransfer::SOURCE_CNPJ => 'FERNANDA_FARAH_TINY_MATRIZ_TOKEN',
                   PurchaseTransfer::TARGET_CNPJ => 'FERNANDA_FARAH_TINY_ECOMMERCE_TOKEN' }.freeze
    UNCERTAIN = PurchaseTransfer::UNCERTAIN + [Tiny::Notes::Unclear]
    STEP_LABELS = { 'import' => 'Dar entrada', 'post_stock' => 'Lançar estoque' }.freeze
    CONFIRMS = { 'import' => 'Cadastrar no Tiny de destino os produtos que não existem e dar entrada desta nota pelo XML (sem estoque)?',
                 'post_stock' => 'Lançar o estoque desta nota no depósito padrão do destino?' }.freeze

    class Error < StandardError; end
    class Unclear < StandardError; end

    def self.token(account) = account.api_token.presence || ENV.fetch(TOKEN_ENVS[account.cnpj].to_s, nil).presence
    def self.normalize(text) = I18n.transliterate(text.to_s).downcase.squish

    # Chave da tela: ligada, o estoque entra sozinho logo depois da entrada (nasce desligada).
    def self.auto_stock?(client) = CustomAutomationSetting.find_by(client:, kind: KIND)&.settings&.fetch('auto_stock', false) == true

    def self.toggle_auto_stock(client)
      setting = CustomAutomationSetting.for(client, KIND)
      on = !auto_stock?(client)
      setting.update!(settings: setting.settings.merge('auto_stock' => on, 'auto_stock_changed_at' => Time.current.iso8601))
      on
    end

    # ---- ações da tela (CRM e app Shopify)

    # create_conflicts: quem clicou conferiu no Tiny que os parecidos são outros produtos, então cria mesmo assim.
    def self.start(note, step, create_conflicts: false)
      raise Error, 'Passo inválido.' unless TinyEntryNote::STEPS.key?(step)

      if create_conflicts && step == 'import' && note.status == 'conflict'
        note.update!(items: note.items.map { |i| i['match'] == 'conflict' ? i.merge('create_anyway' => true) : i })
      end
      raise Error, 'Esta nota já mudou de situação. Atualize a lista.' unless note.claim!(step)

      EntryNoteJob.perform_later(note.id, step)
    end

    # Alguém conferiu no Tiny se o passo sem resposta foi feito. Feito: a entrada pede o id da nota. Não feito: espera o botão.
    def self.resolve(note, done, note_id = nil)
      note_id = note_id.to_s[/\A\d+\z/]
      attributes = case [note.status, done]
                   when ['check_importing', true] then { status: 'imported', in_note_id: note_id }
                   when ['check_importing', false] then { status: 'error' }
                   when ['check_posting', true] then { status: 'completed', stock_posted_at: Time.current }
                   when ['check_posting', false] then { status: 'imported' }
                   end
      raise Error, 'Esta nota não está em conferência.' if attributes.nil?
      raise Error, 'Informe o id da nota de entrada no Tiny (só números).' if attributes.key?(:in_note_id) && note_id.nil?

      changed = TinyEntryNote.where(id: note.id, status: note.status).update_all(attributes.merge(error_message: nil, updated_at: Time.current))
      raise Error, 'Esta nota já mudou de situação. Atualize a lista.' if changed.zero?
    end

    # O estoque da nota já foi lançado direto no Tiny: conclui sem lançar de novo.
    def self.mark_stock_posted(note)
      changed = TinyEntryNote.where(id: note.id, status: 'imported')
                             .update_all(status: 'completed', stock_posted_at: Time.current, error_message: nil, updated_at: Time.current)
      raise Error, 'Só dá para marcar o estoque de nota que já deu entrada e ainda não lançou o estoque.' if changed.zero?
    end

    # Entrada feita à mão (ou que não deve ser feita): a rotina deixa a nota em paz. Clicar de novo devolve para a fila.
    def self.toggle_ignore(note)
      from, to = note.status == 'ignored' ? %w[ignored error] : [TinyEntryNote::IGNORABLE - ['ignored'], 'ignored']
      changed = TinyEntryNote.where(id: note.id, status: from).update_all(status: to, error_message: nil, updated_at: Time.current)
      raise Error, 'Só dá para ignorar nota que ainda não deu entrada.' if changed.zero?
    end

    def self.next_step(note)
      { 'conflict' => 'import', 'error' => 'import', 'imported' => 'post_stock' }[note.status]
    end

    def self.as_json(note)
      { id: note.id, number: note.number, series: note.series, access_key: note.access_key, route: note.route, issued_at: note.issued_at,
        total: note.total, status: note.status, status_label: note.status_label, tone: note.tag_class, running: note.running?,
        needs_check: note.needs_check?, next_step: next_step(note), conflicts: note.conflicts.count { |i| !i['create_anyway'] }, in_note_id: note.in_note_id,
        stock_markable: note.status == 'imported',
        ignorable: note.status.in?(TinyEntryNote::IGNORABLE), error: note.error_message,
        items: note.items.map do |i|
          i.slice('code', 'name', 'quantity', 'unit_value', 'match', 'tiny_id', 'similar', 'parent').merge('match_label' => TinyEntryNote::MATCHES[i['match']])
        end }
    end

    # api: Tiny v2 da filial de destino (produtos, estoque); notes: Tiny v3 da mesma filial (a inclusão pelo XML).
    def initialize(note, api: nil, notes: nil)
      @note = note
      @api = api
      @notes = notes
    end

    def run(step)
      _from, running = TinyEntryNote::STEPS.fetch(step)
      # O worker reiniciou no meio: o job volta, mas o passo pode ter sido feito.
      started = TinyEntryNote.where(id: @note.id, status: running, step_started_at: nil).update_all(step_started_at: Time.current)
      @note.reload
      return interrupted(running) if started.zero?

      send(step)
    rescue Unclear => e
      @note.update!(status: "check_#{running}", error_message: e.message)
    rescue StandardError => e
      @note.update!(status: step == 'import' ? 'error' : 'imported', error_message: e.message.truncate(500))
      raise unless [Error, TinyApi::Error, Tiny::Notes::Error].any? { |type| e.is_a?(type) }
    end

    private

    def interrupted(running)
      return unless @note.status == running

      @note.update!(status: "check_#{running}", error_message: 'O painel reiniciou no meio deste passo.')
    end

    # ---- 1. produtos e entrada

    def import
      # Sem a v3 na filial de destino não dá para incluir o XML: volta para a fila e a rotina tenta de novo depois da conexão.
      unless @note.tiny_account.connected? || @notes
        return @note.update!(status: 'pending', error_message: "Esperando a conexão da #{@note.tiny_account.name} à API v3 do Tiny (Integrações › Tiny).")
      end

      check_company
      # Entrada já feita (à mão ou numa tentativa sem resposta): só guarda o id, não cria nada.
      if (existing = existing_entry)
        return @note.update!(status: 'imported', in_note_id: existing, error_message: "A nota já tinha entrada no Tiny (id #{existing}); nada foi criado.")
      end

      items = @note.items.map { |item| item.merge(lookup(item)) }
      @note.update!(items:)
      blocked = items.any? { |i| i['match'] == 'parent' || (i['match'] == 'conflict' && !i['create_anyway']) }
      return @note.update!(status: 'conflict', error_message: conflict_message) if blocked

      items.select { |i| i['match'] == 'missing' || (i['match'] == 'conflict' && i['create_anyway']) }.each do |item|
        update_item(item['code'], 'match' => 'created', 'tiny_id' => create_product(item), 'tiny_name' => item['name'])
      end
      id = begin
        notes.import_supplier_xml(@note.xml)
      rescue *UNCERTAIN => e
        # Sem resposta clara: a nota pode ter entrado. Se a pesquisa achar, segue; se não, alguém confere.
        existing_entry or raise Unclear, "O Tiny não respondeu direito (#{e.message.truncate(200)}). A nota pode já ter entrado no Tiny de destino."
      end
      id = existing_entry if id.blank?
      raise Unclear, 'O Tiny aceitou o XML, mas não devolveu o id da nota de entrada.' if id.blank?

      warning = natureza_warning(id)
      @note.update!(status: 'imported', in_note_id: id, error_message: warning)
      auto_post_stock unless warning
    end

    # Só depois de uma entrada que esta rotina fez agora: entrada achada pronta no Tiny (feita à mão) pode já ter o estoque,
    # e natureza diferente precisa ser trocada antes. O lançamento é um job à parte, com o mesmo claim do botão.
    def auto_post_stock
      return unless self.class.auto_stock?(@note.client)

      self.class.start(@note, 'post_stock')
    rescue Error
      nil
    end

    def existing_entry
      api.find_entry_invoice(number: @note.number, series: @note.series, issuer_cnpj: @note.source_account.cnpj)
    rescue TinyApi::Error, *UNCERTAIN
      nil
    end

    def check_company
      found = api.account_info['cnpj_cpf'].to_s.gsub(/\D/, '')
      return if found == @note.tiny_account.cnpj

      raise Error, "O token da #{@note.tiny_account.name} é de outra empresa (#{found})."
    end

    # Pelo código (SKU) exato. Sem ele, procura pelo GTIN e pelo nome igual: achou com outro código, alguém confere antes de criar.
    # Código que também é de um produto pai trava a entrada: o Tiny liga o item do XML ao pai e depois não deixa lançar
    # o estoque da nota ("não é possível lançar estoque de notas fiscais em que foi inserido o produto pai").
    def lookup(item)
      # Criado numa tentativa anterior desta nota: continua "criado agora", mesmo que a pesquisa ainda não ache.
      return {} if item['match'] == 'created' && item['tiny_id']

      products = api.products_with_code(item['code'])
      parent, product = products.partition { |p| p['tipoVariacao'] == 'P' }.map(&:first)
      if parent
        return { 'match' => 'parent', 'tiny_id' => product&.dig('id')&.to_s, 'tiny_name' => product&.dig('nome'), 'similar' => nil,
                 'parent' => "id #{parent['id']} (#{parent['nome']})" }
      end
      return { 'match' => 'found', 'tiny_id' => product['id'].to_s, 'tiny_name' => product['nome'], 'similar' => nil, 'parent' => nil } if product

      similar = similar_products(item)
      return { 'match' => 'missing', 'similar' => nil, 'parent' => nil } if similar.empty?

      { 'match' => 'conflict', 'parent' => nil, 'similar' => similar.first(3).map { |p| "#{p['codigo'].presence || 'sem código'} (#{p['nome']})" }.join(', ') }
    end

    def similar_products(item)
      name = self.class.normalize(item['name'])
      by_gtin = item['gtin'].present? ? api.search_products(gtin: item['gtin']) : []
      by_name = api.search_products(item['name']).select { |p| self.class.normalize(p['nome']) == name }
      (by_gtin + by_name).uniq { |p| p['id'] }.reject { |p| p['tipoVariacao'] == 'P' || p['codigo'].to_s == item['code'] }
    end

    def conflict_message
      parents = @note.parent_clashes.map { |i| i['code'] }
      codes = @note.conflicts.reject { |i| i['create_anyway'] }.map { |i| i['code'] }
      messages = []
      if parents.any?
        messages << "#{parents.join(', ')}: o código também é de um produto pai no Tiny de destino, e o Tiny ligaria a nota ao pai " \
                    '(aí o estoque não entra). Troque o código do pai lá e clique em Dar entrada.'
      end
      messages << "#{codes.join(', ')}: há produto parecido com outro código no Tiny de destino. Corrija lá e clique em Dar entrada, ou crie mesmo assim." if codes.any?
      "#{messages.join(' ')} Nada foi cadastrado."
    end

    def create_product(item)
      api.create_product({ 'codigo' => item['code'], 'nome' => item['name'].truncate(120, omission: ''),
                           'unidade' => item['unit'].to_s.upcase.first(3).presence || 'UN', 'preco' => item['unit_value'],
                           'ncm' => item['ncm'], 'origem' => item['origin'].presence || '0', 'gtin' => item['gtin'] }.compact_blank)
    rescue *UNCERTAIN
      # Sem resposta: o produto pode ter sido criado. Pesquisa antes de qualquer outra tentativa.
      product = api.find_product_by_code(item['code'])
      return product['id'].to_s if product

      raise Error, "O Tiny não respondeu ao cadastrar #{item['code']}. Clique em Dar entrada: ele pesquisa antes de criar."
    end

    def update_item(code, attributes)
      @note.update!(items: @note.items.map { |i| i['code'] == code ? i.merge(attributes) : i })
    end

    # O Tiny copia a natureza do XML; se vier outra, avisa (a nota já entrou, então não é erro).
    def natureza_warning(id)
      natureza = api.invoice(id)&.dig('natureza_operacao').to_s
      return if natureza.blank? || self.class.normalize(natureza) == self.class.normalize(NATUREZA)

      "A nota entrou com a natureza \"#{natureza}\". Troque para \"#{NATUREZA}\" no Tiny antes de lançar o estoque."
    rescue TinyApi::Error, *UNCERTAIN
      nil
    end

    # ---- 2. estoque

    def post_stock
      unclear('O estoque pode já ter sido lançado.') { api.post_invoice_stock(@note.in_note_id) }
      @note.update!(status: 'completed', stock_posted_at: Time.current)
    end

    def unclear(hint)
      yield
    rescue *UNCERTAIN
      raise Unclear, "O Tiny não respondeu direito. #{hint}"
    end

    def notes = @notes ||= Tiny::Notes.new(@note.tiny_account)

    def api
      @api ||= begin
        token = self.class.token(@note.tiny_account)
        raise Error, "A #{@note.tiny_account.name} não tem token da API do Tiny." unless token

        TinyApi.new(token)
      end
    end
  end
end
