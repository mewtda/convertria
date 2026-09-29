module BuscaFrete
  module Providers
    Service = Struct.new(:provider, :code, :carrier, :name, :price, :days, keyword_init: true)

    class Error < StandardError
      attr_reader :http_status

      def initialize(message = nil, http_status: nil)
        super(message)
        @http_status = http_status
      end
    end

    ADAPTERS = {
      'frenet' => 'BuscaFrete::Providers::Frenet',
      'melhor_envio' => 'BuscaFrete::Providers::MelhorEnvio',
      'mandae' => 'BuscaFrete::Providers::Mandae',
      'correios' => 'BuscaFrete::Providers::Correios'
    }.freeze

    def self.build(credential)
      ADAPTERS.fetch(credential.provider).constantize.new(credential)
    end
  end
end
