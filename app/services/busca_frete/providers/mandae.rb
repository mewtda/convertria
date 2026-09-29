module BuscaFrete
  module Providers
    # A origem vem do cadastro da conta na Mandaê; a API só recebe o destino.
    class Mandae < Base
      def quote(origin_cep:, destination_cep:, package:)
        host = credential.sandbox? ? 'https://sandbox.api.mandae.com.br' : 'https://api.mandae.com.br'
        data = request(:post, "#{host}/v2/postalcodes/#{destination_cep}/rates",
                       headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json',
                                  'Authorization' => cred('token').to_s },
                       body: { declaredValue: package.value.to_f, weight: package.weight_kg.to_f,
                               height: package.height_cm, width: package.width_cm, length: package.length_cm })
        Array(data['shippingServices']).reject { _1['price'].nil? }.map do |s|
          service(code: s['id'] || s['name'], carrier: 'Mandaê', name: s['name'] || s['id'],
                  price: s['price'], days: s['days'])
        end
      end
    end
  end
end
