module Shopify
  # Módulo "Tabela de medidas" do app da loja: ligar/pausar o provador "Descubra seu tamanho", os números de uso
  # (SizeCharts::Report) e as tabelas cadastradas. Criar e editar tabelas, texto e cor do link ficam no Convertria.
  class SizeChartsController < AppBaseController
    TABS = { 'painel' => 'Painel', 'tabelas' => 'Tabelas' }.freeze

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('tabela_medidas') }

    def page
      @tab = params[:tab].presence_in(TABS.keys) || 'painel'
    end

    def data
      setting = @client.size_chart_setting
      payload = { setting: setting && { active: setting.active?, link_text: setting.link_text } }
      case params[:report]
      when 'painel' then render json: payload.merge(overview)
      when 'tabelas' then render json: payload.merge(charts:)
      else head :not_found
      end
    end

    # Liga ou pausa o provador na loja. Sem configuração ainda, ligar cria com o texto e a cor padrão.
    def toggle
      active = ActiveModel::Type::Boolean.new.cast(params[:active])
      setting = @client.size_chart_setting || (@client.create_size_chart_setting! if active)
      setting&.update!(active:)
      render json: { active: setting&.active? || false }
    end

    private

    def overview
      report = SizeCharts::Report.new(client: @client, preset: params[:periodo])
      label = SizeCharts::Report::PRESETS[report.preset] || "#{I18n.l(report.from)} a #{I18n.l(report.to)}"
      edges = report.edges
      { period: { key: report.preset, label:, presets: SizeCharts::Report::PRESETS },
        totals: { opens: report.opens, recommendations: report.recommendations, selects: report.selects,
                  orders: report.purchase_orders, units: report.units, matched_units: report.matched_units,
                  match_rate: report.match_rate&.round(1), above: edges['above'].to_i },
        funnel: report.funnel.map { |name, value| { label: name, value: } },
        daily: report.daily,
        products: report.products.first(10).map do |p|
          { name: p.name, image: p.image_url, opens: p.opens, recommendations: p.recommendations, selects: p.selects,
            orders: p.orders, units: p.units, match_rate: p.match_rate&.round(1), top_size: p.top_size }
        end }
    end

    def charts
      usage = @client.size_chart_events.where(created_at: 30.days.ago..).group(:size_chart_id, :kind).count
      @client.size_charts.order(:name).map do |chart|
        { id: chart.id, name: chart.name, gender: SizeChart::GENDERS[chart.gender], active: chart.active,
          product_types: chart.product_types, product_tags: chart.product_tags, product_ids: chart.product_ids.size,
          measures: chart.measures.map { |m| { key: m, label: chart.measure_label(m) } },
          rows: chart.rows.map { |r| { size: r['size'], values: chart.measures.index_with { |m| chart.range_text(r.dig('values', m)) } } },
          opens: usage[[chart.id, 'open']].to_i, recommendations: usage[[chart.id, 'recommend']].to_i }
      end
    end
  end
end
