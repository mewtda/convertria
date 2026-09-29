module BuscaFrete
  module Plans
    CATALOG = {
      'basico' => { name: 'Básico', price: BigDecimal('9.00'), quota: 5_000 },
      'profissional' => { name: 'Profissional', price: BigDecimal('19.90'), quota: 15_000 },
      'avancado' => { name: 'Avançado', price: BigDecimal('39.90'), quota: 25_000 }
    }.freeze
    CUSTOM_PREFIX = 'Busca Frete Personalizado #'.freeze

    module_function

    def fetch(key) = CATALOG.fetch(key.to_s)
    def subscription_name(key) = "Busca Frete #{fetch(key)[:name]}"
    def key_for_subscription_name(name) = CATALOG.keys.find { subscription_name(_1) == name }
  end
end
