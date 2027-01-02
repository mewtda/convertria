module CustomAutomations
  # Estoque do Tiny de uma empresa → um local da Shopify (Fernanda Farah: Tiny da 02 → loja Belvedere). Deixa o
  # "disponível" do local igual ao saldo do produto no Tiny: entrada de nota soma, venda (a loja vende pela Rainbow,
  # ligada ao Tiny) e transferência tiram, ajuste à mão também vale. A venda do site por esse local
  # passa para o Tiny da 02 (StoreOrder), então o Tiny é a fonte da verdade e cada rodada grava o saldo exato (não soma
  # nem subtrai: rodar de novo não duplica nada).
  # Exceção: pedido do site separado para a Belvedere que ainda não baixou o estoque da 02 (TinyStoreOrder) é descontado,
  # senão a peça vendida voltaria ao site.
  #
  # Lê pela API v3 (conexão OAuth da conta): o estoque inteiro a cada rodada (GET /estoque, ~45 páginas) e, uma vez por
  # dia, o cadastro, só para saber quais ids são de produto pai (pai não tem saldo próprio e pode repetir o código de uma
  # variação). Só grava na Shopify os SKUs que existem no Tiny; o resto do local fica como está.
  class StoreStockSync
    KIND = 'tiny_store_stock_sync'.freeze
    SHOPIFY_BATCH = 250
    CATALOG_TTL = 24.hours
    LOCK_TTL = 30.minutes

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
      refresh_parents if parents_stale?
      stock = fetch_tiny_stock
      variants = fetch_shopify_variants
      @failures = []
      reserved = TinyStoreOrder.reserved_quantities(client)

      pending = variants.filter_map do |sku, variant|
        next unless stock.key?(sku)

        quantity = [stock[sku] - reserved.fetch(sku, 0), 0].max
        # Fora do local e sem saldo: não precisa entrar no local só para ficar com zero.
        next if variant[:available].nil? && quantity.zero?

        [sku, variant, quantity] unless variant[:available] == quantity
      end
      updated = push(pending)

      {
        'at' => @now.iso8601,
        'tiny_skus' => stock.size,
        'shopify_skus' => variants.size,
        'matched' => variants.count { |sku, _| stock.key?(sku) },
        'missing_in_tiny' => variants.keys.reject { |sku| stock.key?(sku) }.sort.first(200),
        'missing_in_tiny_count' => variants.keys.count { |sku| !stock.key?(sku) },
        'duplicated_skus' => @duplicated_skus.first(200),
        'updated' => updated.first(300),
        'updated_count' => updated.size,
        'failed' => @failures.first(200)
      }
    end

    # ---- Tiny ---------------------------------------------------------------

    def parents_stale?
      state['catalog_at'].blank? || Time.zone.parse(state['catalog_at']) < @now - CATALOG_TTL
    end

    def refresh_parents
      ids = tiny.products.select { |p| p['tipoVariacao'] == 'P' }.map { |p| p['id'].to_s }
      state.merge!('parent_ids' => ids, 'catalog_at' => @now.iso8601)
    end

    # SKU → saldo (o total da empresa ou, com `deposit`, só o daquele depósito). Pai fica de fora; SKU repetido também,
    # porque não dá para saber qual dos dois vale.
    def fetch_tiny_stock
      parents = Array(state['parent_ids']).to_set
      rows = tiny.balances.reject { |row| parents.include?(row['idProduto'].to_s) || row['sku'].to_s.strip.blank? }
      by_sku = rows.group_by { |row| row['sku'].to_s.strip }
      @duplicated_skus = by_sku.select { |_sku, list| list.size > 1 }.keys.sort
      by_sku.reject { |sku, _| @duplicated_skus.include?(sku) }.transform_values { |list| balance(list.first) }
    end

    def balance(row)
      return row['saldo'].to_d.floor unless @deposit

      deposit = Array(row['depositos']).find { |d| d['nome'] == @deposit }
      deposit ? deposit['saldo'].to_d.floor : 0
    end

    def tiny
      @tiny ||= begin
        account = client.tiny_accounts.find_by(cnpj: @account_cnpj)
        raise Error, "Empresa #{@account_cnpj} não cadastrada nas contas do Tiny." unless account
        raise Error, "#{account.name}: API v3 do Tiny não conectada." unless account.connected?

        Tiny::Stock.new(account)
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
      mutation($input: InventorySetQuantitiesInput!, $key: String!) {
        inventorySetQuantities(input: $input) @idempotent(key: $key) { userErrors { field message } }
      }
    GRAPHQL

    ACTIVATE = <<~GRAPHQL.freeze
      mutation($item: ID!, $location: ID!, $available: Int, $key: String!) {
        inventoryActivate(inventoryItemId: $item, locationId: $location, available: $available) @idempotent(key: $key) { userErrors { field message } }
      }
    GRAPHQL

    # changeFromQuantity nulo = grava sem comparar com o saldo atual (o Tiny é a fonte da verdade). Ele e a chave
    # @idempotent são obrigatórios a partir da API 2026-04.
    # Item que ainda não está no local entra já com o saldo (inventoryActivate); o resto vai em lotes de saldo exato.
    def push(rows)
      updated = []
      inactive, active = rows.partition { |_sku, variant, _quantity| variant[:available].nil? }
      inactive.each do |sku, variant, quantity|
        errors = shopify.query(ACTIVATE, variables: { item: variant[:item_id], location: @location_id, available: quantity,
                                                       key: SecureRandom.uuid })
                        .dig('inventoryActivate', 'userErrors')
        record_push(updated, [[sku, variant, quantity]], errors)
      rescue StandardError => e
        @failures << { 'sku' => sku, 'error' => "Shopify: #{e.message.truncate(200)}" }
      end
      active.each_slice(SHOPIFY_BATCH) do |batch|
        quantities = batch.map do |_sku, variant, quantity|
          { inventoryItemId: variant[:item_id], locationId: @location_id, quantity:, changeFromQuantity: nil }
        end
        input = { name: 'available', reason: 'correction', quantities: }
        errors = shopify.query(SET_QUANTITIES, variables: { input:, key: SecureRandom.uuid }).dig('inventorySetQuantities', 'userErrors')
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

    def state
      @state ||= setting.settings.deep_dup
    end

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
