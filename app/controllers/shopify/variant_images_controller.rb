module Shopify
  # Módulo "Imagens por variação" do app da loja: quais fotos cada cor mostra na página do produto.
  class VariantImagesController < AppBaseController
    BULK_SIZE = 5
    CATALOG_SIZE = 50
    HISTORY_SIZE = 10

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('imagens_variacao') }
    rescue_from VariantMedia::ShopifyApi::Error, VariantMedia::Assignment::Invalid do |e|
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def page; end

    def data
      render json: { settings:, history: }
    end

    def save_settings
      merged = VariantMedia::Settings.merge(VariantMedia::Settings::IMAGES, settings, settings_params)
      api.save_shop_setting(VariantMedia::Settings::IMAGES_KEY, merged)
      render json: { settings: merged }
    end

    def products
      render json: api.products(after: params[:after], first: CATALOG_SIZE)
    end

    def product
      product = api.product(params[:id])
      render json: product.except(:variants).merge(color_option: VariantMedia::Assignment.color_option(product)&.dig(:name))
    end

    def save
      assignment = VariantMedia::Assignment.build(api.product(params[:id]), option_name: params[:option].to_s, values: hash_param(:values),
                                                                            others: hash_param(:others))
      configured = assignment['valores'].any?
      configured ? api.save_assignment(params[:id], assignment) : api.clear_assignment(params[:id])
      render json: { assignment:, configured: }
    end

    # Sugestão para a tela: não grava nada, a pessoa confere e salva.
    def suggest
      render json: { assignment: VariantMedia::Assignment.automatic(api.product(params[:id]), method: method_param) }
    end

    # Em massa, poucos produtos por chamada; a tela chama de novo com os próximos até acabar.
    def bulk
      ids = Array(params[:ids]).map(&:to_i).select(&:positive?).first(BULK_SIZE)
      overwrite = ActiveModel::Type::Boolean.new.cast(params[:overwrite])
      render json: { results: ids.map { |id| params[:clear] ? bulk_clear(id) : bulk_fill(id, overwrite) } }
    end

    # No fim de cada preenchimento em massa a tela guarda o resultado, para consultar depois.
    def save_history
      item = params.require(:item).permit(:method_name, :feito, :mantido, :pulado, skipped: %i[id title reason]).to_h
      item = item.merge('at' => Time.current.iso8601, 'skipped' => item['skipped'].to_a.first(100))
      items = [item, *history].first(HISTORY_SIZE)
      api.save_shop_setting(VariantMedia::Settings::HISTORY_KEY, { itens: items })
      render json: { history: items }
    end

    private

    def api = @api ||= VariantMedia::ShopifyApi.new(@client)

    def settings
      @settings ||= VariantMedia::Settings.merge(VariantMedia::Settings::IMAGES, api.shop_setting(VariantMedia::Settings::IMAGES_KEY))
    end

    def history = @history ||= api.shop_setting(VariantMedia::Settings::HISTORY_KEY)['itens'].to_a

    def settings_params
      defaults = VariantMedia::Settings::IMAGES
      lists, simple = defaults.except('cores').partition { |_, default| default.is_a?(Array) }.map { |pairs| pairs.map(&:first) }
      params.require(:settings).permit(*simple, **lists.index_with { [] }, cores: {})
    end

    def method_param = params[:method_name].presence_in(VariantMedia::Assignment::METHODS) || 'automatico'

    def hash_param(key) = params[key].respond_to?(:to_unsafe_h) ? params[key].to_unsafe_h : {}

    def bulk_fill(id, overwrite)
      product = api.product(id)
      base = product.slice(:id, :title)
      return base.merge(status: 'mantido') if product[:assignment].present? && !overwrite

      api.save_assignment(id, VariantMedia::Assignment.automatic(product, method: method_param))
      base.merge(status: 'feito')
    rescue VariantMedia::Assignment::Invalid => e
      base.merge(status: 'pulado', reason: e.message)
    end

    def bulk_clear(id)
      api.clear_assignment(id)
      { id:, status: 'feito' }
    end
  end
end
