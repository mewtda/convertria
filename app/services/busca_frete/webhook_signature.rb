module BuscaFrete
  module WebhookSignature
    module_function

    def valid?(raw_body, header_hmac, secret: BuscaFrete.api_secret)
      return false if header_hmac.blank? || secret.blank?

      expected = Base64.strict_encode64(OpenSSL::HMAC.digest('SHA256', secret, raw_body.to_s))
      ActiveSupport::SecurityUtils.secure_compare(expected, header_hmac.to_s)
    end
  end
end
