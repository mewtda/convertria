module BuscaFrete
  class ProviderCredential < ApplicationRecord
    PROVIDERS = %w[frenet melhor_envio mandae correios].freeze
    ENVIRONMENTS = %w[production sandbox].freeze
    LABELS = {
      'frenet' => 'Frenet', 'melhor_envio' => 'Melhor Envio',
      'mandae' => 'Mandaê', 'correios' => 'Correios (contrato próprio)'
    }.freeze
    FIELDS = {
      'frenet' => [
        { key: 'token', label: 'Token', secret: true, required: true,
          help: 'Painel Frenet → Configurações → Dados da conta → Token.' }
      ],
      'melhor_envio' => [
        { key: 'token', label: 'Token de acesso', secret: true, required: true,
          help: 'Melhor Envio → Integrações → Permissões de acesso → Gerar token (permissão shipping-calculate).' }
      ],
      'mandae' => [
        { key: 'token', label: 'Token da API', secret: true, required: true,
          help: 'Mandaê → Minha conta → API. Sandbox e produção têm tokens diferentes.' }
      ],
      'correios' => [
        { key: 'user', label: 'Usuário do Meu Correios', secret: false, required: true, help: nil },
        { key: 'access_code', label: 'Código de acesso à API', secret: true, required: true,
          help: 'Gerado em cws.correios.com.br → Gestão de acesso a API.' },
        { key: 'postcard', label: 'Cartão de postagem', secret: false, required: true, help: nil },
        { key: 'contract', label: 'Número do contrato', secret: false, required: false, help: 'Opcional.' },
        { key: 'dr', label: 'Código da DR', secret: false, required: false, help: 'Opcional, junto com o contrato.' },
        { key: 'services', label: 'Códigos de serviço', secret: false, required: false,
          help: 'Separados por vírgula. Padrão: 03220 (SEDEX), 03298 (PAC).' }
      ]
    }.freeze

    belongs_to :client

    serialize :credentials, coder: JSON
    encrypts :credentials

    validates :provider, inclusion: { in: PROVIDERS }, uniqueness: { scope: :client_id }
    validates :environment, inclusion: { in: ENVIRONMENTS }
    validate :required_fields_when_enabled

    scope :enabled, -> { where(enabled: true) }

    def label = LABELS.fetch(provider, provider)
    def fields = FIELDS.fetch(provider, [])
    def sandbox? = environment == 'sandbox'
    def credentials = super || {}
    def [](key) = credentials[key.to_s]

    # Campos vazios não apagam o que já está salvo (o form nunca reexibe segredos).
    def merge_credentials(new_values)
      allowed = fields.map { _1[:key] }
      merged = credentials.dup
      new_values.to_h.each do |key, value|
        next unless allowed.include?(key.to_s)

        merged[key.to_s] = value.to_s.strip if value.to_s.strip.present?
      end
      self.credentials = merged
    end

    private

    def required_fields_when_enabled
      return unless enabled

      missing = fields.select { _1[:required] && credentials[_1[:key]].blank? }.map { _1[:label] }
      errors.add(:base, "Preencha: #{missing.join(', ')}") if missing.any?
    end
  end
end
