module Shopify
  # Módulo "Frete" do app da loja: Correios, medidas, taxas de backup, aparência do widget e as cotações feitas.
  class ShippingController < AppBaseController
    FIELDS = %w[origin_cep correios_user correios_postcard default_weight_kg default_length_cm default_width_cm default_height_cm
                length_metafield width_metafield height_metafield extra_days extra_price_fixed extra_price_percent display_mode
                delivery_format title button_text accent_color show_on_product show_on_cart].freeze
    PERIOD = 30.days

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('frete') }
    before_action :set_setting, except: :page
    rescue_from VariantMedia::ShopifyApi::Error, Shipping::CarrierService::Error do |e|
      render json: { error: e.message }, status: :unprocessable_entity
    end
    rescue_from ActiveRecord::RecordInvalid do |e|
      render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    def page; end

    def data = render(json: { settings:, report: })

    def save_settings
      input = params.require(:settings)
      attrs = input.permit(*FIELDS, correios_services: [])
      # O código nunca volta para a tela; em branco, continua o que já estava salvo.
      attrs[:correios_access_code] = input[:correios_access_code] if input[:correios_access_code].present?
      attrs[:fixed_rates] = rates(input[:fixed_rates]) { |r| { free_from: number(r[:free_from]), deadline: r[:deadline].to_s.strip.first(60) } }
      attrs[:backup_rates] = rates(input[:backup_rates]) { |r| { days: Integer(r[:days].to_s, exception: false), region: r[:region].to_s } }
      save_and_publish(attrs)
      render json: { settings: }
    end

    # Liga ou desliga o widget (tema) ou o checkout (CarrierService na Shopify).
    def toggle
      active = ActiveModel::Type::Boolean.new.cast(params[:active])
      case params[:target]
      when 'widget' then save_and_publish(widget_active: active)
      when 'checkout' then toggle_checkout(active)
      else return head(:not_found)
      end
      render json: { settings: }
    end

    def simulate
      grams = (number(params[:weight_kg]).to_f * 1000).round
      item = { 'product_id' => params[:product_id].to_s[/\d+\z/] || '0', 'quantity' => 1, 'grams' => grams, 'price_cents' => 0 }
      result = Shipping::Quote.new(@setting, cep: params[:cep], items: [item], source: 'simulator').call
      render json: { outcome: result.outcome, label: ShippingQuote::OUTCOMES[result.outcome], address: result.address,
                     error: result.error, options: result.options }
    end

    private

    def set_setting
      @setting = @client.shipping_setting || @client.create_shipping_setting!
    end

    # O metafield é gravado dentro da transação: se a Shopify recusar, o painel e a loja não ficam diferentes.
    def save_and_publish(attrs)
      ShippingSetting.transaction do
        @setting.update!(attrs)
        Shipping::Storefront.publish!(@setting)
      end
    end

    def toggle_checkout(active)
      @setting.update!(checkout_active: active)
      service = Shipping::CarrierService.new(@setting)
      active ? service.activate! : service.deactivate!
    rescue Shipping::CarrierService::Error
      @setting.update_columns(checkout_active: !active)
      raise
    end

    def rates(list)
      Array(list).map { |r| { name: r[:name].to_s.strip, price: number(r[:price]), **yield(r) } }
    end

    def number(value) = Float(value.to_s.tr(',', '.'), exception: false)

    def settings
      @setting.as_json(only: FIELDS + %w[correios_services fixed_rates backup_rates widget_active checkout_active])
              .merge('correios_access_code_saved' => @setting.correios_access_code.present?, 'missing' => @setting.missing)
    end

    def report
      quotes = @client.shipping_quotes.where(created_at: PERIOD.ago..)
      days = quotes.group("date(created_at at time zone 'UTC' at time zone 'America/Sao_Paulo')").count
      { total: quotes.count, outcomes: quotes.group(:outcome).count, sources: quotes.group(:source).count,
        average_ms: quotes.where(outcome: 'success').average(:duration_ms)&.round,
        days: (PERIOD.ago.to_date..Date.current).map { |d| { label: I18n.l(d, format: '%d/%m'), value: days[d].to_i } },
        recent: quotes.recent.limit(50).map do |q|
          { at: q.created_at.iso8601, source: ShippingQuote::SOURCES[q.source], outcome: q.outcome, label: ShippingQuote::OUTCOMES[q.outcome],
            cep: q.cep, options: q.options, error: q.error_message }
        end }
    end
  end
end
