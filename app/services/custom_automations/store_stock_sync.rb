module CustomAutomations
  # Estoque do Tiny de uma empresa → um local da Shopify (Fernanda Farah: Tiny da 02 → loja Belvedere). Deixa o
  # "disponível" do local igual ao saldo do produto no Tiny: entrada de nota soma, venda (a loja vende pela Rainbow,
  # ligada ao Tiny) e transferência tiram, ajuste à mão também vale. A Shopify não vende por esse local, então o Tiny
  # é a fonte da verdade e cada rodada grava o saldo exato (não soma nem subtrai: rodar de novo não duplica nada).
  #
  # Guarda em CustomAutomationSetting#settings, como a TinyStockSync:
  #   - tiny_ids:   SKU → id do produto no Tiny (o cadastro é relido uma vez por dia);
  #   - tiny_stock: SKU → saldo no Tiny, pela última leitura.
  # A cada rodada lê o que mudou no Tiny desde a anterior (lista.atualizacoes.estoque) e, dos SKUs da Shopify cujo
  # saldo ainda não conhece, busca até MAX_LOOKUPS_PER_RUN um a um (a primeira sincronização leva algumas rodadas).
  # Só grava na Shopify os SKUs com saldo conhecido; o resto do local fica como está.
  class StoreStockSync
    KIND = 'tiny_store_stock_sync'.freeze
    MAX_LOOKUPS_PER_RUN = 400
    SHOPIFY_BATCH = 250
    SAVE_EVERY = 50
    CATALOG_TTL = 24.hours
    LOCK_TTL = 30.minutes
    CHANGES_MAX_AGE = 25.days
    CHANGES_OVERLAP = 5.minutes
    MAX_PAGES = 200

    class Error < StandardError; end

    attr_reader :client

    def initialize(client, account_cnpj:, location_id:, deposit: nil, now: Time.current, force: false, tiny: nil, shopify: nil)
      @client = client
      @account_cnpj = account_cnpj
      @location_id = "gid://shopify/Location/#{location_id.to_s.split('/').last}"
      @deposit = deposit
      @force = force
      @now = now.in_time_zone(Sales::LocalDate::TIME_ZONE)
      @tiny = tiny
      @shopify = shopify
    end

    def setting
      @setting ||= CustomAutomationSetting.for(client, KIND)
    end

    # Retorna o resumo da rodada (também fica em settings['last_result']), ou nil se desligada ou com outra rodada no meio.
    def call
      return unless @force || setting.enabled?(default: false)
      return unless acquire_lock

      begin
        result = sync
        setting.settings = state.merge('last_result' => result, 'running_since' => nil, 'last_error' => nil)
        setting.last_run_at = @now
        setting.save!
        result
      rescue StandardError => e
        setting.settings = state.merge('last_error' => e.message.truncate(500), 'last_error_at' => @now.iso8601,
                                       'running_since' => nil)
        setting.save!
        raise
      end
    end

    private

    def sync
      refresh_catalog if catalog_stale?
      apply_tiny_changes
      variants = fetch_shopify_variants
      lookup_unknown(variants.keys)

      pending = variants.filter_map do |sku, variant|
        next unless tiny_stock.key?(sku)

        quantity = [tiny_stock[sku].to_i, 0].max
        [sku, variant, quantity] unless variant[:available] == quantity
      end
      updated = push(pending)

      {
        'at' => @now.iso8601,
        'shopify_skus' => variants.size,
        'matched' => variants.count { |sku, _| tiny_ids.key?(sku) },
        'known' => variants.count { |sku, _| tiny_stock.key?(sku) },
        'missing_in_tiny' => variants.keys.reject { |sku| tiny_ids.key?(sku) }.sort.first(200),
        'missing_in_tiny_count' => variants.keys.count { |sku| !tiny_ids.key?(sku) },
        'duplicated_skus' => (@duplicated_skus || state['duplicated_skus'] || []).first(200),
        'updated' => updated.first(300),
        'updated_count' => updated.size,
        'remaining' => variants.count { |sku, _| tiny_ids.key?(sku) && !tiny_stock.key?(sku) },
        'failed' => (@failures || []).first(200)
      }
    end

    # ---- Tiny ---------------------------------------------------------------

    def catalog_stale?
      tiny_ids.empty? || state['catalog_at'].blank? || Time.zone.parse(state['catalog_at']) < @now - CATALOG_TTL
    end

    # SKU → id de tudo que pode ter estoque (variações e simples; pai não tem saldo próprio). SKU repetido no Tiny fica
    # de fora: não dá para saber qual dos dois vale.
    def refresh_catalog
      products = each_page { |page| tiny.products_page(page) }
      candidates = products.reject { |p| p['tipoVariacao'] == 'P' || p['codigo'].blank? }
      by_sku = candidates.group_by { |p| p['codigo'].to_s.strip }
      @duplicated_skus = by_sku.select { |_sku, list| list.size > 1 }.keys.sort
      ids = by_sku.reject { |sku, _| @duplicated_skus.include?(sku) }.transform_values { |list| list.first['id'].to_s }

      state.merge!('tiny_ids' => ids, 'catalog_at' => @now.iso8601, 'duplicated_skus' => @duplicated_skus)
      state['tiny_stock'] = tiny_stock.slice(*ids.keys)
    end

    def apply_tiny_changes
      since = state['changes_checked_at'].presence &&
              Time.zone.parse(state['changes_checked_at']).in_time_zone(Sales::LocalDate::TIME_ZONE)
      if since.nil? || since < @now - CHANGES_MAX_AGE
        # Sem histórico confiável (o Tiny só lista ~30 dias): esquece os saldos e lê tudo de novo.
        state['tiny_stock'] = {}
      else
        changes = each_page { |page| tiny.stock_changes_page(since - CHANGES_OVERLAP, page) }
        changes.each do |product|
          sku = product['codigo'].to_s.strip
          next unless tiny_ids[sku] == product['id'].to_s

          balance = balance(product)
          balance.nil? ? tiny_stock.delete(sku) : tiny_stock[sku] = balance
        end
      end
      state['changes_checked_at'] = @now.iso8601
    end

    # SKUs da Shopify que existem no Tiny e cujo saldo ainda não conhecemos: um por chamada, com limite por rodada.
    def lookup_unknown(skus)
      @failures = []
      unknown = skus.select { |sku| tiny_ids.key?(sku) && !tiny_stock.key?(sku) }
      unknown.first(MAX_LOOKUPS_PER_RUN).each_with_index do |sku, index|
        balance = balance(tiny.stock(tiny_ids[sku]) || {})
        tiny_stock[sku] = balance || 0
      rescue TinyApi::Error => e
        @failures << { 'sku' => sku, 'error' => "Tiny: #{e.message.truncate(200)}" }
      ensure
        save_progress if ((index + 1) % SAVE_EVERY).zero?
      end
    end

    # Saldo do produto: o total da empresa ou, com `deposit`, só o daquele depósito.
    def balance(product)
      return product['saldo'].nil? ? nil : product['saldo'].to_d.floor unless @deposit

      deposit = Array(product['depositos']).map { |d| d['deposito'] || d }.find { |d| d['nome'] == @deposit }
      deposit ? deposit['saldo'].to_d.floor : 0
    end

    def tiny
      @tiny ||= begin
        account = client.tiny_accounts.find_by(cnpj: @account_cnpj)
        raise Error, "Empresa #{@account_cnpj} não cadastrada nas contas do Tiny." unless account

        token = EntryNote.token(account)
        raise Error, "#{account.name}: sem token da API do Tiny." if token.blank?

        TinyApi.new(token)
      end
    end

    # ---- Shopify ------------------------------------------------------------

    # SKU → variante com controle de estoque: id do item de estoque e o disponível no local (nil se o item não está
    # no local). SKU repetido entre variantes fica de fora.
    def fetch_shopify_variants
      counts = Hash.new(0)
      variants = {}
      cursor = nil
      loop do
        page = shopify.query(VARIANTS_QUERY, variables: { cursor:, location: @location_id })['productVariants']
        page['nodes'].each do |node|
          sku = node['sku'].to_s.strip
          item = node['inventoryItem'] || {}
          next if sku.blank? || item['tracked'] == false

          counts[sku] += 1
          level = item['inventoryLevel']
          variants[sku] = { item_id: item['id'], available: level && level['quantities'].first&.dig('quantity').to_i }
        end
        break unless page.dig('pageInfo', 'hasNextPage')

        cursor = page.dig('pageInfo', 'endCursor')
      end
      variants.reject { |sku, _| counts[sku] > 1 }
    end

    VARIANTS_QUERY = <<~GRAPHQL.freeze
      query($cursor: String, $location: ID!) {
        productVariants(first: 250, after: $cursor) {
          pageInfo { hasNextPage endCursor }
          nodes {
            sku
            inventoryItem {
              id tracked
              inventoryLevel(locationId: $location) { quantities(names: ["available"]) { quantity } }
            }
          }
        }
      }
    GRAPHQL

    SET_QUANTITIES = <<~GRAPHQL.freeze
      mutation($input: InventorySetQuantitiesInput!) {
        inventorySetQuantities(input: $input) { userErrors { field message } }
      }
    GRAPHQL

    ACTIVATE = <<~GRAPHQL.freeze
      mutation($item: ID!, $location: ID!, $available: Int) {
        inventoryActivate(inventoryItemId: $item, locationId: $location, available: $available) { userErrors { field message } }
      }
    GRAPHQL

    # Item que ainda não está no local entra já com o saldo (inventoryActivate); o resto vai em lotes de saldo exato.
    def push(rows)
      updated = []
      inactive, active = rows.partition { |_sku, variant, _quantity| variant[:available].nil? }
      inactive.each do |sku, variant, quantity|
        errors = shopify.query(ACTIVATE, variables: { item: variant[:item_id], location: @location_id, available: quantity })
                        .dig('inventoryActivate', 'userErrors')
        record_push(updated, [[sku, variant, quantity]], errors)
      rescue StandardError => e
        @failures << { 'sku' => sku, 'error' => "Shopify: #{e.message.truncate(200)}" }
      end
      active.each_slice(SHOPIFY_BATCH) do |batch|
        input = { name: 'available', reason: 'correction', ignoreCompareQuantity: true,
                  quantities: batch.map { |_sku, variant, quantity| { inventoryItemId: variant[:item_id], locationId: @location_id, quantity: } } }
        errors = shopify.query(SET_QUANTITIES, variables: { input: }).dig('inventorySetQuantities', 'userErrors')
        record_push(updated, batch, errors)
      rescue StandardError => e
        batch.each { |sku, _, _| @failures << { 'sku' => sku, 'error' => "Shopify: #{e.message.truncate(200)}" } }
      end
      updated
    end

    def record_push(updated, rows, errors)
      if Array(errors).any?
        message = errors.map { |e| e['message'] }.join('; ').truncate(200)
        rows.each { |sku, _, _| @failures << { 'sku' => sku, 'error' => "Shopify: #{message}" } }
      else
        rows.each { |sku, variant, quantity| updated << { 'sku' => sku, 'from' => variant[:available], 'to' => quantity } }
      end
    end

    def shopify
      @shopify ||= Shopify::Client.new(client)
    end

    # ---- estado -------------------------------------------------------------

    def each_page
      items = []
      page = 1
      loop do
        list, pages = yield(page)
        items.concat(list)
        break if page >= pages || page >= MAX_PAGES

        page += 1
      end
      items
    end

    def save_progress
      setting.settings = state.merge('running_since' => Time.current.iso8601)
      setting.save!
    end

    def state
      @state ||= setting.settings.deep_dup
    end

    def tiny_ids = (state['tiny_ids'] ||= {})

    def tiny_stock = (state['tiny_stock'] ||= {})

    # Uma rodada por vez: o RoutineJob enfileira de novo a cada 10 min mesmo com a anterior rodando.
    def acquire_lock
      setting.save! if setting.new_record?
      acquired = setting.with_lock do
        running = setting.settings['running_since'].presence && Time.zone.parse(setting.settings['running_since'])
        next false if running && running > Time.current - LOCK_TTL

        setting.update!(settings: setting.settings.merge('running_since' => Time.current.iso8601, 'started_at' => Time.current.iso8601))
      end
      @state = setting.settings.deep_dup
      acquired
    rescue ActiveRecord::RecordNotUnique
      false
    end
  end
end
