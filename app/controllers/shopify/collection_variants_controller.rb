module Shopify
  # Módulo "Variantes na coleção" do app da loja: cada cor vira um card nas páginas de coleção.
  class CollectionVariantsController < AppBaseController
    before_action :authenticate_session_token!, except: :page
    before_action -> { require_module!('variantes_colecao') }
    rescue_from VariantMedia::ShopifyApi::Error do |e|
      render json: { error: e.message }, status: :unprocessable_entity
    end

    def page; end

    def data
      render json: { settings:, collections: api.collections }
    end

    def save_settings
      merged = VariantMedia::Settings.merge(VariantMedia::Settings::COLLECTION, settings, settings_params)
      return render json: { error: 'Informe ao menos uma opção, como Cor.' }, status: :unprocessable_entity if VariantMedia::Settings.missing_option?(merged)

      api.save_shop_setting(VariantMedia::Settings::COLLECTION_KEY, merged)
      render json: { settings: merged }
    end

    private

    def settings_params
      lists = %w[opcoes colecoes_desligadas].index_with { [] }
      params.require(:settings).permit(*(VariantMedia::Settings::COLLECTION.keys - lists.keys - ['por_colecao']), **lists, por_colecao: {})
    end

    def api = @api ||= VariantMedia::ShopifyApi.new(@client)

    def settings
      @settings ||= VariantMedia::Settings.merge(VariantMedia::Settings::COLLECTION, api.shop_setting(VariantMedia::Settings::COLLECTION_KEY))
    end
  end
end
