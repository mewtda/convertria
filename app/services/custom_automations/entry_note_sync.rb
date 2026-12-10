module CustomAutomations
  # Rotina das Notas de Entrada (a cada 10 min): lê as notas de saída da 01 e da 03 e, para cada transferência
  # autorizada de uma para a outra com a natureza da filial, guarda a nota e começa a entrada no destino
  # (EntryNote#import). O estoque fica para o botão. O XML autorizado é quem decide: emitente, destinatário,
  # natureza e data. Cada nota lida fica guardada (mesmo fora da regra) e não é baixada de novo.
  class EntryNoteSync
    ROUTES = [[PurchaseTransfer::SOURCE_CNPJ, PurchaseTransfer::TARGET_CNPJ],
              [PurchaseTransfer::TARGET_CNPJ, PurchaseTransfer::SOURCE_CNPJ]].freeze
    AUTHORIZED = %w[100 150].freeze
    CLOSED = /cancel|deneg|rejeit|inutiliz/i
    MAX_PAGES = 40
    # Transferência aparece no Tiny na hora; olhar só os últimos dias mantém a pesquisa curta (a 03 emite muitas vendas).
    LOOKBACK = 3.days
    # Notas de outro destinatário já baixadas (vendas etc.), para não baixar o XML de novo.
    SEEN_LIMIT = 5000

    def initialize(client, apis: nil)
      @client = client
      @apis = apis || {}
    end

    def call
      @setting = CustomAutomationSetting.for(@client, EntryNote::KIND)
      @seen = Array(@setting.settings['seen']).to_set
      started_at = start_time
      errors = ROUTES.filter_map do |from_cnpj, to_cnpj|
        sync_route(from_cnpj, to_cnpj, started_at)
      rescue TinyApi::Error => e
        "#{from_cnpj}: #{e.message}"
      end
      # Notas que ficaram na fila (job perdido, rotina anterior): o claim não deixa começar duas vezes.
      @client.tiny_entry_notes.where(status: 'pending').includes(:tiny_account).find_each do |note|
        next unless note.tiny_account.connected? # espera a conexão da v3, sem gastar chamadas

        EntryNote.start(note, 'import')
      rescue EntryNote::Error
        nil
      end
      record('refreshed_at' => Time.current.iso8601, 'last_error' => errors.join(' ').presence, 'seen' => @seen.to_a.last(SEEN_LIMIT))
    end

    private

    # Só notas emitidas a partir da primeira vez que a rotina roda (o deploy): o que veio antes foi feito à mão.
    def start_time
      return Time.zone.parse(@setting.settings['started_at']) if @setting.settings['started_at'].present?

      now = Time.current
      @setting.update!(settings: @setting.settings.merge('started_at' => now.iso8601))
      now
    end

    def sync_route(from_cnpj, to_cnpj, started_at)
      from = @client.tiny_accounts.find_by(cnpj: from_cnpj)
      to = @client.tiny_accounts.find_by(cnpj: to_cnpj)
      return if from.nil? || to.nil?

      api = @apis[from_cnpj] || (token = EntryNote.token(from)) && TinyApi.new(token)
      return "#{from.name}: sem token da API do Tiny." unless api

      since = [started_at, LOOKBACK.ago].max.in_time_zone(EntryNote::TIME_ZONE).to_date
      each_note(api, since) { |row| consider(api, row, from, to, started_at) }
      nil
    end

    def each_note(api, since)
      page = 1
      loop do
        rows, pages = api.outgoing_invoices_page(since, page)
        rows.each { |row| yield row }
        break if page >= [pages, MAX_PAGES].min

        page += 1
      end
    end

    def consider(api, row, from, to, started_at)
      id = row['id'].to_s
      return if id.blank? || (row['tipo'].present? && row['tipo'] != 'S') || @seen.include?("#{from.id}:#{id}") || @client.tiny_entry_notes.exists?(source_account: from, source_note_id: id)

      cnpj = (row['cpf_cnpj'] || row.dig('cliente', 'cpf_cnpj')).to_s.gsub(/\D/, '')
      return if cnpj.present? && cnpj != to.cnpj
      return if "#{row['descricao_situacao']} #{row['situacao']}".match?(CLOSED)
      # Saídas da "Compra → 03" já têm a entrada feita por aquele fluxo.
      return if @client.tiny_transfers.exists?(out_note_id: id)

      xml = begin
        api.invoice_xml(id)
      rescue TinyApi::Error
        return # ainda sem XML autorizado: tenta na próxima rodada
      end
      save(xml, id, from, to, started_at)
    end

    def save(xml, id, from, to, started_at)
      attributes = parse(xml)
      return if attributes.nil? || !attributes.delete(:authorized) # sem protocolo ainda: tenta na próxima rodada
      # Nota de outra empresa ou para outro destinatário (venda etc.): não é transferência, nem guarda.
      return @seen << "#{from.id}:#{id}" if [attributes.delete(:emitter), attributes.delete(:dest)] != [from.cnpj, to.cnpj]

      reason = skip_reason(attributes, started_at)
      note = @client.tiny_entry_notes.create!(source_account: from, source_note_id: id, tiny_account: to, xml:,
                                              status: reason ? 'skipped' : 'pending', error_message: reason, **attributes)
      EntryNote.start(note, 'import') unless reason
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    def skip_reason(attributes, started_at)
      if EntryNote.normalize(attributes[:natureza]) != EntryNote.normalize(EntryNote::NATUREZA)
        "Natureza \"#{attributes[:natureza]}\": só entra \"#{EntryNote::NATUREZA}\"."
      elsif attributes[:issued_at].nil? || attributes[:issued_at] < started_at
        'Emitida antes de a rotina começar.'
      end
    end

    def parse(xml)
      doc = Nokogiri::XML(xml.to_s).remove_namespaces!
      return if doc.at_xpath('//infNFe').nil?

      text = ->(path, node = doc) { node.at_xpath(path)&.text.to_s.strip }
      items = doc.xpath('//det').map do |det|
        gtin = text.call('prod/cEAN', det)
        { 'code' => text.call('prod/cProd', det), 'name' => text.call('prod/xProd', det), 'ncm' => text.call('prod/NCM', det),
          'unit' => text.call('prod/uCom', det), 'quantity' => text.call('prod/qCom', det).to_d.to_s('F').delete_suffix('.0'),
          'unit_value' => text.call('prod/vUnCom', det).to_d.to_s('F'), 'gtin' => gtin.match?(/\A\d{8,14}\z/) ? gtin : '',
          'origin' => text.call('imposto/ICMS/*/orig', det) }
      end
      { emitter: text.call('//emit/CNPJ'), dest: text.call('//dest/CNPJ'), authorized: text.call('//protNFe//cStat').in?(AUTHORIZED),
        access_key: text.call('//protNFe//chNFe').presence || doc.at_xpath('//infNFe')['Id'].to_s.delete_prefix('NFe'),
        number: text.call('//ide/nNF'), series: text.call('//ide/serie'), natureza: text.call('//ide/natOp'),
        issued_at: Time.zone.parse(text.call('//ide/dhEmi')), total: text.call('//total/ICMSTot/vNF').to_d, items: }
    end

    def record(values)
      @setting.reload if @setting.persisted?
      @setting.update!(settings: @setting.settings.merge(values), last_run_at: Time.current)
    end
  end
end
