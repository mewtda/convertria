module Shopify
  # Módulo "De volta ao estoque" do app da loja: ligar/pausar o "avise-me", números do período, quem está
  # esperando e a planilha dos pedidos de aviso.
  class BackInStockController < AppBaseController
    RECENT_LIMIT = 30

    before_action :authenticate_session_token!, except: %i[page download]
    before_action -> { require_module!('de_volta_ao_estoque') }

    def page; end

    def data
      setting = @client.back_in_stock_setting
      return render json: { setting: nil } unless setting

      period = Campaigns::Period.from_params(params)
      result = BackInStock::Performance.new(@client, period).call
      alerts = @client.back_in_stock_alerts
      render json: {
        setting: { active: setting.active?, button_text: setting.button_text },
        period: { key: period.key, label: period.label, presets: Campaigns::Period::PRESETS },
        totals: result.totals.to_h.merge(revenue: result.totals.revenue.to_f),
        funnel: result.funnel,
        waiting: { people: alerts.pending.count, variants: alerts.pending.distinct.count(:shopify_variant_id),
                   value: alerts.pending.sum(:price).to_f },
        top: alerts.pending.grouped_by_variant('demand').limit(20).map do |g|
          { product: g.product_title, variant: g.variant_title, sku: g.sku, image: g.image_url, people: g.alerts_count,
            value: g.demand_value.to_f, since: g.first_requested_at&.iso8601 }
        end,
        recent: alerts.order(created_at: :desc).limit(RECENT_LIMIT).map do |a|
          { product: a.product_title, variant: a.variant_title, email: a.email, phone: a.phone, status: a.status,
            created_at: a.created_at.iso8601, notified_at: a.notified_at&.iso8601 }
        end
      }
    end

    # Liga ou pausa o botão "avise-me" na loja. Sem configuração ainda, ligar cria com os textos padrão.
    def toggle
      active = ActiveModel::Type::Boolean.new.cast(params[:active])
      setting = @client.back_in_stock_setting || (@client.create_back_in_stock_setting! if active)
      setting&.update!(active:)
      render json: { active: setting&.active? || false }
    end

    def export_link
      token = verifier.generate({ 'client_id' => @client.id, 'periodo' => params.permit(:periodo, :de, :ate).to_h }, expires_in: 5.minutes)
      render json: { url: shopify_app_back_in_stock_download_url(client_slug: @client.slug, token:) }
    end

    def download
      data = verifier.verify(params[:token])
      return head :not_found unless data['client_id'] == @client.id

      sheet = Spreadsheets::BackInStockAlerts.new(@client, Campaigns::Period.from_params(data['periodo'].symbolize_keys))
      send_data sheet.to_xlsx, filename: sheet.filename, type: sheet.content_type
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      render plain: 'Link vencido. Gere a planilha de novo pelo app.', status: :gone
    end

    private

    def verifier = Rails.application.message_verifier(:back_in_stock_export)
  end
end
