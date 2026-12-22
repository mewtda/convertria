module Shopify
  # Módulo "Imagens por variação" do app da loja: quais fotos cada cor mostra na página do produto.
  class VariantImagesController < AppBaseController
    BULK_SIZE = 5

    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('imagens_variacao') }
    rescue_from VariantMedia::ShopifyApi::Error, VariantMedia::Assignment::Invalid do |e|
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def page; end

    def data
      render json: { settings: }
    end

    def save_settings
      merged = VariantMedia::Settings.merge(VariantMedia::Settings::IMAGES, settings,
                                            params.require(:settings).permit(*VariantMedia::Settings::IMAGES.keys))
      api.save_shop_setting(VariantMedia::Settings::IMAGES_KEY, merged)
      render json: { settings: merged }
    end

    def products
      render json: api.products(search: params[:q].to_s.first(100), after: params[:after])
    end

    def product
      product = api.product(params[:id])
      render json: product.except(:variants).merge(color_option: VariantMedia::Assignment.color_option(product)&.dig(:name))
    end

    def save
      assignment = VariantMedia::Assignment.build(api.product(params[:id]), option_name: params[:option].to_s, values: values_param)
      if assignment['valores'].empty?
        api.clear_assignment(params[:id])
      else
        api.save_assignment(params[:id], assignment)
      end
      render json: { assignment:, configured: assignment['valores'].any? }
    end

    # Sugestão para a tela: não grava nada, a pessoa confere e salva.
    def suggest
      render json: { assignment: VariantMedia::Assignment.automatic(api.product(params[:id]), method: method_param) }
    end

    # Em massa, uma página de produtos por chamada; a tela chama de novo com o `next` até acabar.
    def bulk
      page = api.products(after: params[:after], first: BULK_SIZE)
      overwrite = ActiveModel::Type::Boolean.new.cast(params[:overwrite])
      results = page[:products].map { |row| bulk_row(row, overwrite) }
      render json: { results:, next: page[:next] }
    end

    private

    def api = @api ||= VariantMedia::ShopifyApi.new(@client)

    def settings
      @settings ||= VariantMedia::Settings.merge(VariantMedia::Settings::IMAGES, api.shop_setting(VariantMedia::Settings::IMAGES_KEY))
    end

    def method_param = params[:method_name].presence_in(VariantMedia::Assignment::METHODS) || 'ordem'

    def values_param = params[:values].respond_to?(:to_unsafe_h) ? params[:values].to_unsafe_h : {}

    def bulk_row(row, overwrite)
      base = row.slice(:id, :title)
      return base.merge(status: 'mantido') if row[:configured] && !overwrite
      return base.merge(status: 'pulado', reason: 'sem mais de uma cor') if (VariantMedia::Assignment.color_option(row)&.dig(:values)&.size || 0) < 2

      api.save_assignment(row[:id], VariantMedia::Assignment.automatic(api.product(row[:id]), method: method_param))
      base.merge(status: 'feito')
    rescue VariantMedia::Assignment::Invalid => e
      base.merge(status: 'pulado', reason: e.message)
    end
  end
end
