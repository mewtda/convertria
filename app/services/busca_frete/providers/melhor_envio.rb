module BuscaFrete
  module Providers
    class MelhorEnvio < Base
      def quote(origin_cep:, destination_cep:, package:)
        host = credential.sandbox? ? 'https://sandbox.melhorenvio.com.br' : 'https://www.melhorenvio.com.br'
        data = request(:post, "#{host}/api/v2/me/shipment/calculate",
                       headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json',
                                  'Authorization' => "Bearer #{cred('token')}",
                                  'User-Agent' => "Busca Frete (#{BuscaFrete.contact_email})" },
                       body: {
                         from: { postal_code: origin_cep }, to: { postal_code: destination_cep },
                         package: { height: package.height_cm, width: package.width_cm, length: package.length_cm,
                                    weight: package.weight_kg.to_f },
                         options: { insurance_value: package.value.to_f, receipt: false, own_hand: false }
                       })
        Array(data).reject { _1['error'].present? || _1['price'].blank? }.map do |s|
          service(code: s['id'], carrier: s.dig('company', 'name'), name: s['name'],
                  price: s['custom_price'].presence || s['price'],
                  days: s['custom_delivery_time'].presence || s['delivery_time'])
        end
      end
    end
  end
end
