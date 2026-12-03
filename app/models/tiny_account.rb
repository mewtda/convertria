# Conta do Tiny/Olist de um cliente, uma por CNPJ, com o token da API v2. Sem token salvo, os fluxos usam o do servidor.
class TinyAccount < ApplicationRecord
  SECRETS = %i[api_token].freeze
  # A versão anterior do código ainda roda durante o deploy; estas colunas saíram.
  self.ignored_columns += %w[app_client_id app_client_secret access_token refresh_token access_token_expires_at connected_at connection_error]

  belongs_to :client

  encrypts :api_token

  normalizes :cnpj, with: ->(value) { value.to_s.gsub(/\D/, '') }
  normalizes :api_token, with: ->(value) { value.strip.presence }

  validates :name, presence: true
  validates :cnpj, length: { is: 14, message: 'deve ter 14 dígitos' }, uniqueness: { scope: :client_id }

  def formatted_cnpj = cnpj.sub(/\A(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})\z/, '\1.\2.\3/\4-\5')
end
