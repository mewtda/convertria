module BuscaFrete
  # Uma chamada = uma tentativa gravada (sempre), com o resultado de cada provedor.
  class QuoteService
    Result = Struct.new(:status, :body, keyword_init: true)

    VISITOR_LIMIT_PER_MINUTE = 30
    SHOP_LIMIT_PER_MINUTE = 1_200
    CACHE_TTL = 10.minutes
    LOCK_TTL = 15.seconds
    LOCK_WAIT = 6
    PROVIDERS_DEADLINE = 10
    UNAVAILABLE = 'Não foi possível calcular o frete agora.'.freeze

    def self.call(**kwargs) = new(**kwargs).call

    def initialize(client:, params:, visitor:)
      @client = client
      @params = params
      @started = monotonic
      @provider_results = []
      origin = params[:origin].to_s
      @attempt = client.quote_attempts.build(
        origin: QuoteAttempt::ORIGINS.include?(origin) ? origin : 'product',
        destination_cep: params[:cep].to_s.gsub(/\D/, '').first(8),
        visitor_hash: Digest::SHA256.hexdigest("#{BuscaFrete.ip_salt}:#{visitor}")
      )
    end

    def call
      return finish('rate_limited', 429, { error: 'rate_limited', message: 'Muitas consultas. Tente em instantes.' }) if rate_limited?
      return finish(@client.status == 'quota_exceeded' ? 'quota_exceeded' : 'inactive', 200, { hidden: true }) unless @client.serving?
      return finish('inactive', 200, { hidden: true }, 'configuração incompleta') unless configured?
      return finish('invalid_cep', 422, { error: 'invalid_cep', message: 'CEP inválido.' }) unless @attempt.destination_cep.match?(/\A\d{8}\z/)

      items = PackageBuilder.normalize_items(@params[:items])
      @attempt.items = items
      @attempt.invoice_value = items.sum { _1['price_cents'] * _1['quantity'] } / 100.0

      cached = BuscaFrete.cache.read(cache_key(items))
      return finish('cache_hit', 200, cached) if cached

      # Mesma consulta já em andamento (drawer + carrinho, re-render): espera o resultado
      # dela em vez de cotar e cobrar de novo.
      unless acquire_lock
        cached = wait_for_cached_result
        return finish('cache_hit', 200, cached) if cached
      end

      begin
        body, outcome = quote(items)
        if QuoteAttempt::COUNTED_OUTCOMES.include?(outcome)
          return finish('quota_exceeded', 200, { hidden: true }) unless Quota.consume!(@client)

          @attempt.counted = true
          BuscaFrete.cache.write(cache_key(items), body, expires_in: CACHE_TTL)
        end
      ensure
        BuscaFrete.cache.delete(lock_key)
      end
      finish(outcome, 200, body)
    rescue PackageBuilder::InvalidItems => e
      finish('invalid_request', 422, { error: 'invalid_request', message: 'Não foi possível ler os itens.' }, e.message)
    rescue StandardError => e
      Rails.logger.error("[BuscaFrete] erro na cotação #{@client.shop_domain}: #{e.class}: #{e.message}")
      finish('error', 500, { error: 'error', message: UNAVAILABLE }, "#{e.class}: #{e.message}")
    end

    private

    def configured?
      @client.setting.origin_cep.present? && @client.provider_credentials.enabled.exists?
    end

    def quote(items)
      setting = @client.setting
      dimensions = ProductDimensions.fetch(@client, items.map { _1['product_id'] })
      package = PackageBuilder.new(setting, dimensions).build(items)
      services = run_providers(setting.origin_cep, package)
      return [{ options: [], error: 'unavailable', message: UNAVAILABLE }, 'all_providers_failed'] if @provider_results.none? { _1[:ok] }

      result = RulesEngine.new(setting).apply(services, invoice_value: package.value)
      body = { options: result[:options], free_shipping_applied: result[:free_shipping_applied], cep_formatted: cep_formatted }
      return [body.merge(message: 'Nenhuma opção de entrega para este CEP.'), 'no_options'] if result[:options].empty?

      [body, 'success']
    end

    def run_providers(origin_cep, package)
      credentials = @client.provider_credentials.enabled.to_a
      threads = credentials.map { |cred| Thread.new { quote_provider(cred, origin_cep, package) } }
      deadline = monotonic + PROVIDERS_DEADLINE
      threads.each_with_index do |thread, index|
        remaining = [deadline - monotonic, 0].max
        @provider_results << (thread.join(remaining)&.value ||
          { provider: credentials[index].provider, ok: false, services: [], error_message: 'tempo limite geral', duration_ms: PROVIDERS_DEADLINE * 1000 })
      end
      @provider_results.flat_map { _1[:services] }
    end

    def quote_provider(cred, origin_cep, package)
      started = monotonic
      services = Providers.build(cred).quote(origin_cep: origin_cep, destination_cep: @attempt.destination_cep, package: package)
      { provider: cred.provider, ok: true, services: services, duration_ms: elapsed_ms(started) }
    rescue Providers::Error => e
      { provider: cred.provider, ok: false, services: [], http_status: e.http_status, error_message: e.message, duration_ms: elapsed_ms(started) }
    rescue StandardError => e
      { provider: cred.provider, ok: false, services: [], error_message: "#{e.class}: #{e.message}".first(500), duration_ms: elapsed_ms(started) }
    end

    def rate_limited?
      minute = Time.now.to_i / 60
      counter("rl:v:#{@client.id}:#{@attempt.visitor_hash}:#{minute}") > VISITOR_LIMIT_PER_MINUTE ||
        counter("rl:s:#{@client.id}:#{minute}") > SHOP_LIMIT_PER_MINUTE
    end

    def counter(key)
      BuscaFrete.cache.write(key, 0, expires_in: 2.minutes, unless_exist: true, raw: true)
      BuscaFrete.cache.increment(key, 1, expires_in: 2.minutes).to_i
    end

    def cache_key(items)
      @cache_key ||= begin
        version = [@client.setting.updated_at.to_f, @client.provider_credentials.maximum(:updated_at).to_f].join('-')
        digest = Digest::SHA1.hexdigest(items.sort_by { [_1['product_id'], _1['variant_id'].to_s] }.to_json)
        "quote:#{@client.id}:#{@attempt.destination_cep}:#{digest}:#{version}"
      end
    end

    def lock_key = "#{@cache_key}:lock"

    def acquire_lock
      BuscaFrete.cache.write(lock_key, 1, expires_in: LOCK_TTL, unless_exist: true)
    end

    def wait_for_cached_result
      deadline = monotonic + LOCK_WAIT
      while monotonic < deadline
        sleep 0.2
        cached = BuscaFrete.cache.read(@cache_key)
        return cached if cached
      end
      nil
    end

    def cep_formatted = "#{@attempt.destination_cep[0, 5]}-#{@attempt.destination_cep[5, 3]}"

    def finish(outcome, status, body, error_message = nil)
      @attempt.assign_attributes(outcome: outcome, error_message: error_message,
                                 options_returned: Array(body[:options]), options_count: Array(body[:options]).size,
                                 duration_ms: elapsed_ms(@started))
      save_attempt
      Result.new(status: status, body: body)
    end

    def save_attempt
      @attempt.save!
      @provider_results.each do |r|
        @attempt.provider_results.create!(
          provider: r[:provider], ok: r[:ok], http_status: r[:http_status], duration_ms: r[:duration_ms],
          services_count: r[:services].size, raw_services: r[:services].map(&:to_h), error_message: r[:error_message]
        )
      end
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("[BuscaFrete] falha ao gravar tentativa: #{e.message}")
    end

    def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def elapsed_ms(started) = ((monotonic - started) * 1000).round
  end
end
