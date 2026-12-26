# Provador de tamanho na loja: liga/desliga, token do script e aparência do link "Descubra seu tamanho".
class SizeChartSetting < ApplicationRecord
  WIDGET_HOST = BackInStockSetting::WIDGET_HOST

  belongs_to :client
  has_secure_token :public_token

  validates :link_text, presence: true, length: { maximum: 60 }
  validates :accent_color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }

  def script_url = "#{WIDGET_HOST}/widget/size_chart.js"
  def snippet = %(<script src="#{script_url}" data-token="#{public_token}" async></script>)

  # Só o site e os domínios Shopify da própria loja podem usar o script (mesma regra do Avise-me).
  def allowed_origin?(origin) = client.storefront_origin?(origin)
end
