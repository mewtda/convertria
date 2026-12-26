class BackInStockSetting < ApplicationRecord
  WIDGET_HOST = 'https://www.mewtda.com.br'.freeze

  belongs_to :client
  belongs_to :email_template, optional: true

  has_secure_token :public_token

  scope :active, -> { where(active: true) }

  validates :button_text, :modal_title, presence: true, length: { maximum: 80 }
  validates :accent_color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }
  validate :email_template_belongs_to_client

  def script_url
    "#{WIDGET_HOST}/widget/back_in_stock.js"
  end

  # O site e todos os domínios ligados à loja na Shopify.
  def allowed_origin?(origin) = client.storefront_origin?(origin)

  private

  def email_template_belongs_to_client
    return if email_template_id.blank? || client.email_templates.exists?(email_template_id)

    errors.add(:email_template_id, 'não pertence a esta loja')
  end
end
