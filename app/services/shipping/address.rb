module Shipping
  # Bairro e cidade do CEP (ViaCEP), para mostrar no widget e reconhecer CEP que não existe.
  # Só o CEP sai daqui. Fora do ar, devolve nil e a cotação segue sem o endereço.
  module Address
    NOT_FOUND = 'not_found'.freeze
    TIMEOUT = 2

    module_function

    def lookup(cep)
      cached = BuscaFrete.cache.read("cep:#{cep}")
      return cached if cached

      response = HTTParty.get("https://viacep.com.br/ws/#{cep}/json/", timeout: TIMEOUT)
      return unless response.success? && response.parsed_response.is_a?(Hash)

      data = response.parsed_response
      result = data['erro'].present? ? NOT_FOUND : [data['bairro'].presence, "#{data['localidade']} - #{data['uf']}"].compact.join(', ')
      BuscaFrete.cache.write("cep:#{cep}", result, expires_in: result == NOT_FOUND ? 1.day : 30.days)
      result
    rescue StandardError => e
      Rails.logger.warn("[Frete] ViaCEP indisponível: #{e.class}")
      nil
    end
  end
end
