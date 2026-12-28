module Widget
  # Provador de tamanho na página de produto da loja (public/widget/size_chart.js).
  # config: a tabela do produto (pelo id, tipo e tags que a própria página da Shopify informa).
  # open / recommend: registram o uso e calculam o tamanho; só aceitos do site da loja.
  class SizeChartController < ApplicationController
    skip_before_action :authenticate_user!, :redirect_affiliate_to_events!
    protect_from_forgery with: :null_session

    rate_limit to: 30, within: 1.minute, only: %i[open recommend pick], with: -> { head :too_many_requests }

    before_action :set_setting
    before_action :require_allowed_origin!, only: %i[open recommend pick]

    def show_config
      expires_in 5.minutes, public: true
      chart = SizeChart.for_product(@setting.client, product_id: params[:product_id], product_type: params[:type],
                                                     tags: Array(params[:tags]))
      return render(json: { active: false }) unless chart

      render json: {
        active: true, link_text: @setting.link_text, accent_color: @setting.accent_color,
        chart: { id: chart.id, name: chart.name, gender: chart.gender,
                 measures: chart.measures.map { |m| { key: m, label: chart.measure_label(m) } },
                 rows: chart.rows.map { |r| { size: r['size'], values: chart.measures.index_with { |m| chart.range_text(r.dig('values', m)) } } } }
      }
    end

    def open
      chart = @setting.client.size_charts.find_by(id: params[:chart_id])
      @setting.client.size_chart_events.create!(kind: 'open', size_chart: chart, product_handle: handle, shopify_product_id: product_id,
                                                created_at: Time.current)
      head :no_content
    end

    # A cliente clicou em "Selecionar tamanho" depois da recomendação.
    def pick
      chart = @setting.client.size_charts.find_by(id: params[:chart_id])
      size = params[:size].to_s.strip.first(40).presence
      return head(:unprocessable_entity) unless size

      @setting.client.size_chart_events.create!(kind: 'select', size_chart: chart, product_handle: handle, shopify_product_id: product_id,
                                                size:, created_at: Time.current)
      head :no_content
    end

    def recommend
      chart = @setting.client.size_charts.active.find_by(id: params[:chart_id])
      return head(:not_found) unless chart

      result = SizeCharts::Recommender.new(
        chart, height: params[:height], weight: params[:weight], age: params[:age], abdomen: params[:abdomen],
               hip: params[:hip], fit: params[:fit], known: known_measures, only: Array(params[:sizes]).map(&:to_s)
      ).call
      return render(json: { error: 'Confira altura e peso.' }, status: :unprocessable_entity) unless result

      # passive: o widget recalculou sozinho com as medidas salvas no navegador (selo ao lado do link),
      # sem a cliente abrir o provador — não entra nas métricas de recomendação.
      unless ActiveModel::Type::Boolean.new.cast(params[:passive])
        @setting.client.size_chart_events.create!(
          kind: 'recommend', size_chart: chart, product_handle: handle, shopify_product_id: product_id, size: result.size,
          created_at: Time.current,
          inputs: { height: params[:height].to_i, weight: params[:weight].to_i, age: params[:age].to_i, fit: params[:fit].to_i,
                    known: known_measures.present?, edge: result.edge }
        )
      end
      render json: { size: result.size, fit: result.fit, edge: result.edge }
    end

    private

    def set_setting
      @setting = SizeChartSetting.where(active: true).find_by(public_token: params[:token].to_s)
      head :not_found unless @setting
    end

    # Há navegador que não manda o Origin; nesse caso vale o Referer, que também traz o site que chamou.
    def require_allowed_origin!
      head :forbidden unless @setting.allowed_origin?(request.origin.presence || request.referer)
    end

    def handle = params[:product_handle].to_s.first(200).presence
    def product_id = params[:product_id].to_s[/\A\d{1,20}\z/]

    def known_measures
      raw = params[:known].respond_to?(:permit) ? params[:known].permit(:busto, :cintura, :quadril).to_h : {}
      raw.transform_values(&:to_f).select { |_, v| v.between?(40, 200) }
    end
  end
end
