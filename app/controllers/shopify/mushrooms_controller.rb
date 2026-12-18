module Shopify
  # Módulo "Mushrooms" do app da loja: os cupons que o portal de assinaturas da Mushin cria pelo Convertria
  # (ShopifyProxy), a mesma lista da aba "Mushrooms" das automações personalizadas do CRM.
  class MushroomsController < AppBaseController
    PER_PAGE = 25

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('mushrooms') }

    def page; end

    def data
      scope = @client.shopify_proxy_calls.coupons
      scope = scope.where(status: %w[error blocked]) if params[:filtro] == 'erros'
      pages = [(scope.count.to_f / PER_PAGE).ceil, 1].max
      page = params[:pagina].to_i.clamp(1, pages)
      month = @client.shopify_proxy_calls.where(created_at: 30.days.ago.., status: 'ok')
      render json: { enabled: ShopifyProxy.enabled?(@client), page:, pages:, total: scope.count,
                     stats: { coupons: month.where(operation: 'discountCodeBasicCreate').count,
                              free_shipping: month.where(operation: 'discountCodeFreeShippingCreate').count,
                              errors: @client.shopify_proxy_calls.where(created_at: 30.days.ago..,
                                                                        status: %w[
                                                                          error blocked
                                                                        ]).count },
                     calls: scope.recent.offset((page - 1) * PER_PAGE).limit(PER_PAGE).map(&:as_json_for_app) }
    end

    def toggle
      setting = CustomAutomationSetting.for(@client, ShopifyProxy::KIND)
      setting.enabled = !setting.enabled?(default: true)
      setting.save!
      render json: { enabled: setting.enabled?,
                     message: setting.enabled? ? 'Cupons do portal ligados.' : 'Cupons do portal desligados.' }
    end
  end
end
