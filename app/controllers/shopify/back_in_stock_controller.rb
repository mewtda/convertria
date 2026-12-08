module Shopify
  # Módulo "De volta ao estoque" do app da loja: ligar/pausar o "avise-me" e os relatórios (painel, produtos,
  # pedidos de aviso, avisos enviados e receita), cada um com planilha. E-mail e aparência ficam no Convertria.
  class BackInStockController < AppBaseController
    TABS = { 'painel' => 'Painel', 'produtos' => 'Produtos', 'pedidos' => 'Pedidos de aviso', 'avisos' => 'Avisos enviados',
             'receita' => 'Receita' }.freeze
    REPORTS = { 'painel' => :overview, 'produtos' => :products, 'pedidos' => :requests, 'avisos' => :notifications,
                'receita' => :revenue }.freeze

    before_action :authenticate_session_token!, except: %i[page download]
    before_action -> { require_module!('de_volta_ao_estoque') }

    def page
      @tab = params[:tab].presence_in(TABS.keys) || 'painel'
    end

    def data
      method = REPORTS[params[:report]] or return head(:not_found)
      setting = @client.back_in_stock_setting
      return render json: { setting: nil } unless setting

      report = BackInStock::AppReport.new(@client, report_params)
      render json: { setting: { active: setting.active? },
                     period: { key: report.period.key, label: report.period.label, presets: Campaigns::Period::PRESETS },
                     **report.public_send(method) }
    end

    # Liga ou pausa o botão "avise-me" na loja. Sem configuração ainda, ligar cria com os textos padrão.
    def toggle
      active = ActiveModel::Type::Boolean.new.cast(params[:active])
      setting = @client.back_in_stock_setting || (@client.create_back_in_stock_setting! if active)
      setting&.update!(active:)
      render json: { active: setting&.active? || false }
    end

    def export_link
      kind = params[:report].presence_in(Spreadsheets::BackInStockReport::KINDS) || 'completo'
      token = verifier.generate({ 'client_id' => @client.id, 'kind' => kind, 'params' => report_params.to_h }, expires_in: 5.minutes)
      render json: { url: shopify_app_back_in_stock_download_url(client_slug: @client.slug, token:) }
    end

    def download
      data = verifier.verify(params[:token])
      return head :not_found unless data['client_id'] == @client.id

      report = BackInStock::AppReport.new(@client, data['params'].symbolize_keys)
      sheet = Spreadsheets::BackInStockReport.new(report, data['kind'])
      send_data sheet.to_xlsx, filename: sheet.filename, type: sheet.content_type
    rescue ActiveSupport::MessageVerifier::InvalidSignature
      render plain: 'Link vencido. Gere a planilha de novo pelo app.', status: :gone
    end

    private

    def report_params = params.permit(:periodo, :de, :ate, :status, :q, :ordem, :pagina)

    def verifier = Rails.application.message_verifier(:back_in_stock_export)
  end
end
