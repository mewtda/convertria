module Shopify
  # Chamado pela Shopify no checkout (CarrierService) para saber as opções de frete. O endereço tem um token secreto por
  # loja e a Shopify assina o corpo com o secret do app.
  # Qualquer falha nossa vira taxa de backup; sem nenhuma cadastrada, o 404 manda a Shopify usar a dela.
  class ShippingRatesController < ActionController::Base
    skip_forgery_protection

    before_action :set_setting
    before_action :verify_signature!

    def create
      return render json: { rates: [] } unless @setting.checkout_active? && @setting.client.shopify_app_module?('frete')
      return render json: { rates: [] } unless destination['country'].to_s.casecmp?('BR') && items.any?

      result = Shipping::Quote.new(@setting, cep:, items:, source: 'checkout').call
      return head(:not_found) if result.options.empty? && result.error

      render json: { rates: rates(result.options) }
    rescue StandardError => e
      Rails.logger.error("[Frete] checkout do cliente #{@setting.client_id}: #{e.class}: #{e.message}")
      options = Shipping::Quote.backup_options(@setting, cep)
      options.any? ? render(json: { rates: rates(options) }) : head(:not_found)
    end

    private

    def set_setting
      @setting = ShippingSetting.find_by(checkout_token: params[:token].to_s)
      head :not_found unless @setting
    end

    def verify_signature!
      signature = request.headers['X-Shopify-Hmac-Sha256'].to_s
      # Sem o cabeçalho, vale o token secreto do endereço; com ele, a assinatura tem que bater.
      return if signature.blank?

      expected = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', @setting.client.shopify_api_secret.to_s, request.raw_post))
      head :unauthorized unless ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end

    def rate = @rate ||= params.permit(rate: {}).to_h['rate'] || {}
    def destination = rate['destination'] || {}
    def cep = destination['postal_code'].to_s.gsub(/\D/, '')

    # Cartão-presente e outros itens sem envio não entram no pacote.
    def items
      Array(rate['items']).reject { |i| i['requires_shipping'] == false }
                          .map { |i| i.slice('product_id', 'variant_id', 'quantity', 'grams').merge('price_cents' => i['price']) }
    end

    # Mesmo formato que a loja já usava no CotaFrete: "SEDEX · 3 dias úteis" e, embaixo, "Estimativa de entrega 27/10".
    def rates(options)
      options.map do |o|
        { service_name: [o[:name], term(o[:delivery_days])].compact.join(' · '), service_code: o[:id],
          description: "Estimativa de entrega #{delivery_date(o[:delivery_days]).strftime('%d/%m')}", currency: 'BRL',
          total_price: (BigDecimal(o[:price].to_s) * 100).round.to_i.to_s }
      end
    end

    def term(days)
      return if days.zero?

      days == 1 ? '1 dia útil' : "#{days} dias úteis"
    end

    def delivery_date(days)
      date = Time.zone.today
      days.times { date = date.next_weekday }
      date
    end
  end
end
