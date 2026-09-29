module BuscaFrete
  # https://shopify.dev/docs/apps/build/online-store/display-dynamic-data#calculate-a-digital-signature
  module ProxySignature
    module_function

    def valid?(query_params, secret: BuscaFrete.api_secret)
      params = query_params.to_h.transform_keys(&:to_s)
      signature = params.delete('signature').to_s
      return false if signature.empty? || secret.blank?

      message = params.sort.map { |key, value| "#{key}=#{Array(value).join(',')}" }.join
      expected = OpenSSL::HMAC.hexdigest('SHA256', secret, message)
      ActiveSupport::SecurityUtils.secure_compare(expected, signature)
    end
  end
end
