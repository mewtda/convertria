module BuscaFrete
  module AppHelper
    OUTCOMES = {
      'success' => ['Sucesso', 'success'], 'no_options' => ['Sem opções', 'warning'],
      'all_providers_failed' => ['Provedores falharam', 'critical'], 'invalid_cep' => ['CEP inválido', 'neutral'],
      'invalid_request' => ['Requisição inválida', 'neutral'], 'quota_exceeded' => ['Cota esgotada', 'critical'],
      'inactive' => ['Inativo', 'neutral'], 'rate_limited' => ['Limite de consultas', 'warning'],
      'cache_hit' => ['Cache (não contou)', 'info'], 'error' => ['Erro', 'critical']
    }.freeze
    ORIGINS = { 'product' => 'Produto', 'cart' => 'Carrinho', 'drawer' => 'Drawer' }.freeze

    def bf_outcome_badge(outcome)
      label, tone = OUTCOMES.fetch(outcome, [outcome, 'neutral'])
      content_tag('s-badge', label, tone: tone)
    end

    def bf_origin(origin) = ORIGINS.fetch(origin, origin)
    def bf_number(value) = number_with_delimiter(value, delimiter: '.')
    def bf_usd(value) = "US$ #{number_with_precision(value, precision: 2, separator: ',', delimiter: '.')}"

    def bf_usage_tone(client)
      return 'critical' if client.usage_percent >= 100
      return 'warning' if client.usage_percent >= 80

      'ok'
    end

    def bf_editor_url(client, **params)
      "https://#{client.shop_domain}/admin/themes/current/editor?#{params.to_query}"
    end
  end
end
