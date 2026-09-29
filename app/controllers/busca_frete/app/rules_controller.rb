module BuscaFrete
  module App
    class RulesController < BaseController
      DECIMALS = %w[extra_price_fixed extra_price_percent free_shipping_threshold default_weight_kg
                    default_length_cm default_width_cm default_height_cm].freeze
      TEXTS = %w[origin_cep display_mode delivery_format free_shipping_label extra_days].freeze

      # "1.234,56" → 1234.56 · "10,5" → 10.5 · "10.5" → 10.5 · "" → nil
      def self.decimal(value)
        str = value.to_s.strip
        return nil if str.empty?

        str = str.delete('.').tr(',', '.') if str.include?(',')
        BigDecimal(str, exception: false)
      end

      def edit
        @setting = current_client.setting
        @known_services = known_services
      end

      def update
        setting = current_client.setting
        attrs = params.permit(*TEXTS).to_h
        DECIMALS.each { attrs[_1] = self.class.decimal(params[_1]) if params.key?(_1) }
        # Checkbox desmarcado não é enviado: só zera quando o form completo chega (ele sempre manda origin_cep).
        if params.key?(:origin_cep)
          attrs['include_cart_on_product'] = params[:include_cart_on_product] == 'true'
          attrs['hidden_services'] = Array(params[:hidden_services]).map(&:to_s)
        end
        if params.key?(:service_renames)
          attrs['service_renames'] = params.require(:service_renames).permit!.to_h
                                           .transform_values { _1.to_s.strip }.reject { |_, v| v.blank? }
        end
        setting.update(attrs) ? render_saved('Regras salvas') : render_errors(setting)
      end

      private

      def known_services
        from_tests = current_client.provider_credentials.flat_map(&:known_services)
        from_quotes = QuoteAttemptProvider.joins(:quote_attempt)
                                          .where(busca_frete_quote_attempts: { client_id: current_client.id }, ok: true)
                                          .order(created_at: :desc).limit(50).flat_map(&:raw_services)
        (from_tests + from_quotes).map { _1.transform_keys(&:to_s) }
                                  .uniq { "#{_1['provider']}:#{_1['code']}" }
                                  .sort_by { [_1['provider'].to_s, _1['name'].to_s] }
      end
    end
  end
end
