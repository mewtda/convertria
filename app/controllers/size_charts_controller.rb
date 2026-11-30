# Loja › Tabelas de medidas: as tabelas por modelagem, o provador "Descubra seu tamanho" na loja
# (script, texto do link, cor) e os números de uso.
class SizeChartsController < ApplicationController
  include ClientScoped

  before_action :set_client
  before_action :require_client!
  before_action :set_chart, only: %i[edit update destroy]

  def index
    @setting = setting
    @charts = @client.size_charts.order(:name)
    since = 30.days.ago
    events = @client.size_chart_events.where(created_at: since..)
    @opens = events.where(kind: 'open').count
    @recommendations = events.where(kind: 'recommend').count
    @top_sizes = events.where(kind: 'recommend').group(:size).count.sort_by { |_, n| -n }.first(8)
    @by_chart = events.group(:size_chart_id, :kind).count
  end

  def new
    @chart = @client.size_charts.new(measures: %w[busto cintura quadril], rows: [{ 'size' => '', 'values' => {} }] * 4)
  end

  def create
    @chart = @client.size_charts.new(chart_params)
    if @chart.save
      redirect_to size_charts_path, notice: "Tabela \"#{@chart.name}\" criada."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @chart.update(chart_params)
      redirect_to size_charts_path, notice: "Tabela \"#{@chart.name}\" salva."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @chart.destroy
    redirect_to size_charts_path, notice: "Tabela \"#{@chart.name}\" apagada."
  end

  def update_settings
    if setting.update(params.require(:size_chart_setting).permit(:active, :link_text, :accent_color))
      redirect_to size_charts_path, notice: 'Provador salvo.'
    else
      redirect_to size_charts_path, alert: setting.errors.full_messages.to_sentence
    end
  end

  # Cria as tabelas padrão com os tamanhos que a loja vende (não mexe nas existentes).
  def import_defaults
    created = SizeCharts::DefaultTables.new(@client).call
    notice = created.any? ? "#{created.size} tabela(s) criada(s): #{created.map(&:name).join(', ')}. Confira as medidas." : 'As tabelas padrão já existem.'
    redirect_to size_charts_path, notice:
  end

  private

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  def set_chart
    @chart = @client.size_charts.find(params[:id])
  end

  def setting
    @setting ||= @client.size_chart_setting || @client.create_size_chart_setting!
  end

  # Linhas do editor: rows[][size] e rows[][<medida>] = "84-88".
  def chart_params
    permitted = params.require(:size_chart).permit(:name, :gender, :active, :product_types, :product_tags, :product_ids, measures: [])
    measures = Array(permitted[:measures]).select { |m| SizeChart::MEASURES.key?(m) }
    rows = Array(params[:rows]).map { |row| row.respond_to?(:permit) ? row.permit(:size, *SizeChart::MEASURES.keys).to_h : {} }
    permitted.merge(
      measures:,
      rows: rows.map do |row|
        { 'size' => row['size'].to_s.strip,
          'values' => measures.to_h { |m| [m, SizeChart.parse_range(row[m])] }.compact }
      end
    )
  end
end
