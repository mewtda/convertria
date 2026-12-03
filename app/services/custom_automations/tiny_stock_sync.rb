module CustomAutomations
  # Estoque da Shopify → Tiny (feita para a Fernanda Farah, serve pra qualquer loja com Tiny): lê o estoque
  # de todas as variantes da Shopify, acha no Tiny o produto com o mesmo SKU (código) e faz um balanço no
  # depósito configurado, deixando o Tiny igual à Shopify.
  #
  # Pra não gastar uma chamada do Tiny por SKU a cada rodada, guarda em CustomAutomationSetting#settings:
  #   - tiny_ids:   SKU → id do produto no Tiny (o cadastro é relido uma vez por dia);
  #   - tiny_stock: SKU → saldo do depósito no Tiny, conforme a última leitura ou o último balanço nosso.
  # A cada rodada lê do Tiny o que mudou desde a anterior (lista.atualizacoes.estoque — vendas, ajustes
  # manuais), atualiza o tiny_stock e só manda balanço do que estiver diferente da Shopify. Cada rodada
  # manda no máximo MAX_UPDATES_PER_RUN balanços; o resto vai na próxima (o RoutineJob roda a cada 10 min),
  # então a primeira sincronização completa leva algumas rodadas.
  class TinyStockSync
    KIND = 'tiny_stock_sync'.freeze
    MAX_UPDATES_PER_RUN = 400
    SAVE_EVERY = 50
    CATALOG_TTL = 24.hours
    LOCK_TTL = 30.minutes
    # O Tiny só lista alterações de ~30 dias; passado disso o tiny_stock é jogado fora e tudo é reenviado.
    CHANGES_MAX_AGE = 25.days
    CHANGES_OVERLAP = 5.minutes
    MAX_PAGES = 200

    class Error < StandardError; end

    attr_reader :client

    # force: "Rodar agora" na tela — roda mesmo com a rotina desligada.
    def initialize(client, token_env:, deposit:, now: Time.current, force: false, tiny: nil, shopify: nil)
      @client = client
      @token_env = token_env
      @deposit = deposit
      @force = force
      @now = now.in_time_zone(Sales::LocalDate::TIME_ZONE)
      @tiny = tiny
      @shopify = shopify
    end

    def setting
      @setting ||= CustomAutomationSetting.for(client, KIND)
    end

    # Retorna o resumo da rodada (também fica em settings['last_result']), ou nil se outra rodada está no meio.
    def call
      return unless @force || setting.enabled?(default: false)
      return unless acquire_lock

      begin
        result = sync
        setting.settings = state.merge('last_result' => result, 'running_since' => nil, 'last_error' => nil,
                                       'last_duration' => (Time.current - Time.zone.parse(state['started_at'])).round)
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
      shopify_stock = fetch_shopify_stock

      pending = shopify_stock.filter_map do |sku, quantity|
        id = tiny_ids[sku]
        [sku, id, quantity] if id && tiny_stock[sku] != quantity
      end
      sent = push(pending.first(MAX_UPDATES_PER_RUN))

      {
        'at' => @now.iso8601,
        'shopify_skus' => shopify_stock.size,
        'matched' => shopify_stock.count { |sku, _| tiny_ids.key?(sku) },
        'missing_in_tiny' => shopify_stock.keys.reject { |sku| tiny_ids.key?(sku) }.sort.first(200),
        'missing_in_tiny_count' => shopify_stock.keys.count { |sku| !tiny_ids.key?(sku) },
        'duplicated_skus' => (@duplicated_skus || state['duplicated_skus'] || []).first(200),
        'updated' => sent,
        'remaining' => [pending.size - sent.size, 0].max,
        'failed' => @failures || []
      }
    end

    # ---- Tiny ---------------------------------------------------------------

    def catalog_stale?
      tiny_ids.empty? || state['catalog_at'].blank? || Time.zone.parse(state['catalog_at']) < @now - CATALOG_TTL
    end

    # SKU → id de tudo que pode ter estoque (variações e simples; pai não tem saldo próprio). SKU repetido
    # no Tiny fica de fora — não dá pra saber qual dos dois atualizar.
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
        # Sem histórico confiável: esquece o que achava que o Tiny tinha e reenvia tudo.
        state['tiny_stock'] = {}
      else
        changes = each_page { |page| tiny.stock_changes_page(since - CHANGES_OVERLAP, page) }
        changes.each do |product|
          sku = product['codigo'].to_s.strip
          next unless tiny_ids[sku] == product['id'].to_s

          tiny_stock[sku] = deposit_balance(product)
        end
      end
      state['changes_checked_at'] = @now.iso8601
    end

    def deposit_balance(product)
      deposit = Array(product['depositos']).map { |d| d['deposito'] || d }.find { |d| d['nome'] == @deposit }
      deposit ? deposit['saldo'].to_i : nil
    end

    def push(rows)
      @failures = []
      sent = []
      rows.each_with_index do |(sku, id, quantity), index|
        tiny.set_stock(id, quantity, deposit: @deposit, note: 'Estoque da Shopify (Mewtda)')
        tiny_stock[sku] = quantity
        sent << { 'sku' => sku, 'quantity' => quantity }
      rescue TinyApi::Error => e
        @failures << { 'sku' => sku, 'error' => e.message.truncate(200) }
      ensure
        save_progress if ((index + 1) % SAVE_EVERY).zero?
      end
      sent
    end

    # Grava no meio da rodada: se o worker reiniciar, a próxima não reenvia o que já foi.
    def save_progress
      setting.settings = state.merge('running_since' => Time.current.iso8601)
      setting.save!
    end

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

    def tiny
      @tiny ||= begin
        token = ENV.fetch(@token_env, nil)
        raise Error, "Token do Tiny não configurado (#{@token_env})" if token.blank?

        TinyApi.new(token)
      end
    end

    # ---- Shopify ------------------------------------------------------------

    # SKU → estoque disponível somando todos os locais. Ignora variantes sem controle de estoque e SKUs
    # repetidos entre variantes da Shopify (não dá pra saber qual quantidade vale). Negativo vira zero.
    def fetch_shopify_stock
      counts = Hash.new(0)
      stock = {}
      cursor = nil
      loop do
        page = shopify.query(variants_query(cursor))['productVariants']
        page['nodes'].each do |node|
          sku = node['sku'].to_s.strip
          next if sku.blank? || node.dig('inventoryItem', 'tracked') == false

          counts[sku] += 1
          stock[sku] = [node['inventoryQuantity'].to_i, 0].max
        end
        break unless page.dig('pageInfo', 'hasNextPage')

        cursor = page.dig('pageInfo', 'endCursor')
      end
      stock.reject { |sku, _| counts[sku] > 1 }
    end

    def variants_query(cursor)
      after = cursor ? ", after: #{cursor.to_json}" : ''
      <<~GRAPHQL
        {
          productVariants(first: 250#{after}) {
            pageInfo { hasNextPage endCursor }
            nodes { sku inventoryQuantity inventoryItem { tracked } }
          }
        }
      GRAPHQL
    end

    def shopify
      @shopify ||= Shopify::Client.new(client)
    end

    # ---- estado -------------------------------------------------------------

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

        setting.update!(settings: setting.settings.merge('running_since' => Time.current.iso8601, 'started_at' => Time.current.iso8601,
                                                         'queued_at' => nil))
      end
      @state = setting.settings.deep_dup
      acquired
    rescue ActiveRecord::RecordNotUnique
      false
    end
  end
end
