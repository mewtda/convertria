# Provador de tamanho na loja: liga/desliga, token do script e aparência do link "Descubra seu tamanho".
class SizeChartSetting < ApplicationRecord
  WIDGET_HOST = BackInStockSetting::WIDGET_HOST

  belongs_to :client
  has_secure_token :public_token

  validates :link_text, presence: true, length: { maximum: 60 }
  validates :accent_color, format: { with: /\A#[0-9a-fA-F]{6}\z/ }

  def script_url = "#{WIDGET_HOST}/widget/size_chart.js"
  def snippet = %(<script src="#{script_url}" data-token="#{public_token}" async></script>)

  # Só o site e o domínio Shopify da própria loja podem usar o script (mesma regra do Avise-me).
  def allowed_origin?(origin)
    origin.present? && allowed_hosts.include?(host_of(origin))
  end

  private

  def allowed_hosts
    [client.site_url, client.shopify_shop_url].compact_blank.map { |url| host_of(url) }.uniq
  end

  def host_of(url)
    URI.parse(url.match?(%r{\Ahttps?://}) ? url : "https://#{url}").host.to_s.delete_prefix('www.')
  rescue URI::InvalidURIError
    ''
  end
end
