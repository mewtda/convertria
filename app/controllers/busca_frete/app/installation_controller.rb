module BuscaFrete
  module App
    class InstallationController < BaseController
      def show
        @client = current_client
      end
    end
  end
end
