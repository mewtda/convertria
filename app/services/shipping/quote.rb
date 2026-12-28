module Shipping
  # A cotação do widget, do checkout e do simulador. Correios sem resposta: valem as taxas de backup da região.
  class Quote
    Result = Struct.new(:outcome, :options, :address, :error, keyword_init: true) do
      def backup? = outcome == 'backup'
    end
    CACHE_TTL = 10.minutes

    def initialize(setting, cep:, items:, source:)
      @setting = setting
      @cep = cep.to_s.gsub(/\D/, '')
      @raw_items = items
      @source = source
    end

    def call
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = quote
      record(result, ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
      result
    end

    # Taxas cadastradas para a região do CEP; as da região valem no lugar das de todo o Brasil.
    def self.backup_options(setting, cep)
      region = Region.for(cep)
      rates = setting.backup_rates.select { |r| r['region'] == region }.presence || setting.backup_rates.select { |r| r['region'] == 'todas' }
      services = rates.each_with_index.map do |r, i|
        BuscaFrete::Providers::Service.new(provider: 'backup', code: "#{r['region']}-#{i}", carrier: '', name: r['name'],
                                           price: BigDecimal(r['price'].to_s), days: r['days'])
      end
      engine = BuscaFrete::RulesEngine.new(BackupRules.new(setting))
      engine.apply(services, invoice_value: 0)[:options]
    end

    # O preço e o prazo de backup saem como foram cadastrados, sem os acréscimos das regras.
    BackupRules = Struct.new(:setting) do
      delegate :delivery_format, :free_shipping_label, :hidden_services, :service_renames, :free_shipping_threshold, to: :setting
      def extra_days = 0
      def extra_price_fixed = 0
      def extra_price_percent = 0
      def display_mode = 'all'
    end

    private

    def quote
      return Result.new(outcome: 'invalid_cep', options: []) unless @cep.match?(/\A\d{8}\z/)

      items = BuscaFrete::PackageBuilder.normalize_items(@raw_items)
      address = Thread.new { Address.lookup(@cep) }
      options = options_for(items)
      Result.new(outcome: options.any? ? 'success' : 'no_options', options:, address: place(address))
    rescue BuscaFrete::Providers::Error => e
      return Result.new(outcome: 'cep_not_found', options: []) if address&.value == Address::NOT_FOUND

      options = self.class.backup_options(@setting, @cep)
      Result.new(outcome: options.any? ? 'backup' : 'no_options', options:, address: place(address), error: e.message)
    end

    def options_for(items)
      cached = BuscaFrete.cache.read(cache_key(items))
      return cached if cached
      raise BuscaFrete::Providers::Error, 'Correios não configurados' unless @setting.configured?

      package = BuscaFrete::PackageBuilder.new(@setting, Dimensions.new(@setting).fetch(items.pluck('product_id'))).build(items)
      services = Correios.for(@setting).quote(origin_cep: @setting.origin_cep, destination_cep: @cep, package:)
      options = BuscaFrete::RulesEngine.new(@setting).apply(services, invoice_value: package.value)[:options]
      # Com algum serviço faltando (lento ou com erro), a próxima consulta tenta de novo.
      BuscaFrete.cache.write(cache_key(items), options, expires_in: CACHE_TTL) if services.size == @setting.correios_services.size
      options
    end

    def place(thread) = thread&.value.then { |v| v unless v == Address::NOT_FOUND }

    def cache_key(items)
      digest = Digest::SHA256.hexdigest(items.sort_by { |i| [i['product_id'], i['variant_id'].to_s] }.to_json)
      "frete:#{@setting.id}:#{@setting.updated_at.to_f}:#{Date.current}:#{@cep}:#{digest}"
    end

    def record(result, duration)
      @setting.client.shipping_quotes.create!(source: @source, outcome: result.outcome, cep: @cep.first(8), duration_ms: duration,
                                              options: result.options.map { |o| o.slice(:name, :price, :delivery_days) },
                                              error_message: result.error&.first(250))
    rescue ActiveRecord::ActiveRecordError => e
      Rails.logger.error("[Frete] cotação não registrada: #{e.message}")
    end
  end
end
