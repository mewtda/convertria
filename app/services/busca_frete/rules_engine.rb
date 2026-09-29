module BuscaFrete
  # Ordem: ocultar → renomear → prazo extra → preço extra → ordenar → frete grátis → exibição → rótulos.
  class RulesEngine
    include ActionView::Helpers::NumberHelper

    def initialize(setting, today: Time.zone.today)
      @setting = setting
      @today = today
    end

    def apply(services, invoice_value:)
      options = services.map { to_option(_1) }
      options.reject! { Array(@setting.hidden_services).include?(_1[:id]) }
      options.each { adjust(_1) }
      options.sort_by! { [_1[:price], _1[:delivery_days]] }
      free = apply_free_shipping(options, invoice_value)
      { options: select_for_display(options).map { present(_1) }, free_shipping_applied: free }
    end

    private

    def to_option(service)
      { id: "#{service.provider}:#{service.code}", provider: service.provider, carrier: service.carrier,
        name: service.name, price: service.price, delivery_days: service.days, free: false }
    end

    def adjust(option)
      option[:name] = (@setting.service_renames || {})[option[:id]].presence || option[:name]
      option[:delivery_days] += @setting.extra_days
      price = option[:price] + @setting.extra_price_fixed + (option[:price] * @setting.extra_price_percent / 100)
      option[:price] = [price.round(2), BigDecimal('0')].max
    end

    def apply_free_shipping(options, invoice_value)
      threshold = @setting.free_shipping_threshold
      return false if threshold.nil? || options.empty? || invoice_value < threshold

      options.first[:price] = BigDecimal('0')
      options.first[:free] = true
      true
    end

    def select_for_display(options)
      return options if options.empty?

      cheapest = options.first
      fastest = options.min_by { [_1[:delivery_days], _1[:price]] }
      case @setting.display_mode
      when 'cheapest' then [cheapest]
      when 'fastest' then [fastest]
      when 'cheapest_and_fastest' then [cheapest, fastest].uniq
      else options
      end
    end

    def present(option)
      option.merge(price: option[:price].to_f,
                   price_formatted: option[:free] ? @setting.free_shipping_label : brl(option[:price]),
                   delivery_label: delivery_label(option[:delivery_days]))
    end

    def brl(value) = number_to_currency(value, unit: 'R$ ', separator: ',', delimiter: '.', format: '%u%n')

    def delivery_label(days)
      return "Chega até #{add_business_days(@today, days).strftime('%d/%m')}" if @setting.delivery_format == 'date'

      days <= 1 ? 'Até 1 dia útil' : "Até #{days} dias úteis"
    end

    def add_business_days(date, days)
      remaining = days
      while remaining.positive?
        date += 1
        remaining -= 1 unless date.saturday? || date.sunday?
      end
      date
    end
  end
end
