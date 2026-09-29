module BuscaFrete
  module App
    class AppearanceController < BaseController
      FIELDS = %w[drawer_title drawer_button_text drawer_primary_color drawer_text_color drawer_border_radius].freeze

      def edit
        @setting = current_client.setting
      end

      def update
        setting = current_client.setting
        setting.update(params.permit(*FIELDS).to_h) ? render_saved('Aparência salva') : render_errors(setting)
      end
    end
  end
end
