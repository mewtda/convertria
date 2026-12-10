# Conta do Tiny/Olist de um cliente, uma por CNPJ. `api_token` é o token da API v2; `app_client_*` é o aplicativo da
# API v3, que o admin autoriza por OAuth (Tiny::Oauth). O refresh token da v3 dura 1 dia: Tiny::RefreshTokensJob renova.
class TinyAccount < ApplicationRecord
  SECRETS = %i[api_token app_client_secret].freeze

  belongs_to :client
  has_many :entry_notes, class_name: 'TinyEntryNote', dependent: :delete_all
  has_many :outgoing_entry_notes, class_name: 'TinyEntryNote', foreign_key: :source_account_id, dependent: :delete_all, inverse_of: :source_account

  encrypts :api_token, :app_client_secret, :access_token, :refresh_token

  normalizes :cnpj, with: ->(value) { value.to_s.gsub(/\D/, '') }
  normalizes :api_token, :app_client_id, :app_client_secret, with: ->(value) { value.strip.presence }

  validates :name, presence: true
  validates :cnpj, length: { is: 14, message: 'deve ter 14 dígitos' }, uniqueness: { scope: :client_id }

  # Trocar o aplicativo ou o CNPJ invalida a autorização anterior.
  before_update :reset_connection, if: -> { app_client_id_changed? || app_client_secret_changed? || cnpj_changed? }

  scope :connected, -> { where.not(refresh_token: nil) }

  def app_configured? = app_client_id.present? && app_client_secret.present?
  def connected? = refresh_token.present? && connection_error.blank?
  def formatted_cnpj = cnpj.sub(/\A(\d{2})(\d{3})(\d{3})(\d{4})(\d{2})\z/, '\1.\2.\3/\4-\5')

  def reset_connection
    assign_attributes(access_token: nil, refresh_token: nil, access_token_expires_at: nil, connected_at: nil,
                      connection_error: nil)
  end
end
