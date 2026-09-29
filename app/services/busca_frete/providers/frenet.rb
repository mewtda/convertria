module BuscaFrete
  module Providers
    class Frenet < Base
      URL = 'https://api.frenet.com.br/shipping/quote'.freeze

      def quote(origin_cep:, destination_cep:, package:)
        data = request(:post, URL,
                       headers: { 'Content-Type' => 'application/json', 'Accept' => 'application/json', 'token' => cred('token').to_s },
                       body: {
                         SellerCEP: origin_cep, RecipientCEP: destination_cep, ShipmentInvoiceValue: package.value.to_f,
                         ShippingItemArray: [{ Height: package.height_cm, Length: package.length_cm, Width: package.width_cm,
                                               Weight: package.weight_kg.to_f, Quantity: 1, SKU: 'busca-frete', Category: 'Produtos' }],
                         RecipientCountry: 'BR'
                       })
        # "ShippingSevicesArray" (sic) é o nome real do campo na API da Frenet.
        Array(data['ShippingSevicesArray']).reject { _1['Error'].to_s == 'true' || _1['ShippingPrice'].nil? }.map do |s|
          service(code: s['ServiceCode'], carrier: s['Carrier'], name: s['ServiceDescription'],
                  price: s['ShippingPrice'], days: s['DeliveryTime'])
        end
      end
    end
  end
end
