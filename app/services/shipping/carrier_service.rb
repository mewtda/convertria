module Shipping
  # Liga e desliga a cotação do Convertria no checkout da Shopify (CarrierService). Precisa da permissão write_shipping.
  class CarrierService
    class Error < StandardError; end

    NAME = 'Convertria Frete'.freeze

    def initialize(setting, gql: nil)
      @setting = setting
      @gql = gql
    end

    def activate! = @setting.carrier_service_gid.present? ? update(true) : create

    def deactivate!
      update(false) if @setting.carrier_service_gid.present?
    end

    private

    def create
      data = mutate(<<~GQL, 'carrierServiceCreate', name: NAME, callbackUrl: @setting.callback_url, supportsServiceDiscovery: false, active: true)
        mutation($input: DeliveryCarrierServiceCreateInput!) {
          carrierServiceCreate(input: $input) { carrierService { id } userErrors { field message } }
        }
      GQL
      @setting.update_columns(carrier_service_gid: data.dig('carrierService', 'id'))
    end

    def update(active)
      mutate(<<~GQL, 'carrierServiceUpdate', id: @setting.carrier_service_gid, callbackUrl: @setting.callback_url, active:)
        mutation($input: DeliveryCarrierServiceUpdateInput!) {
          carrierServiceUpdate(input: $input) { carrierService { id } userErrors { field message } }
        }
      GQL
    end

    def mutate(query, field, **input)
      data = gql.query(query, variables: { input: })[field]
      errors = data['userErrors'].to_a
      raise Error, errors.pluck('message').join(', ') if errors.any?

      data
    rescue Error
      raise
    rescue StandardError => e
      raise Error, 'A loja ainda não liberou a permissão de frete (write_shipping). Conecte a Shopify de novo em Integrações, no Convertria.' if e.message.match?(/access denied|access scope|permission/i)

      raise Error, "A Shopify não aceitou: #{e.message}"
    end

    def gql = @gql ||= Shopify::Client.new(@setting.client)
  end
end
