# Chamadas para as lojas (*.myshopify.com) saem por um proxy de IP fixo, para caber na lista de IPs
# permitidos (IP allowlist) dos apps no Dev Dashboard da Shopify. O Heroku não tem IP de saída fixo.
#
# Liga com SHOPIFY_PROXY_URL (ou o FIXIE_URL / QUOTAGUARDSTATIC_URL do add-on), no formato
# http://usuario:senha@host:porta. Sem a variável, nada muda. O resto do tráfego (Meta, SES, Tiny...)
# continua saindo direto.
#
# Tudo que fala com a Shopify passa por Net::HTTP.new (gem shopify_api e HTTParty), então o desvio é feito ali.
module ShopifyAdminProxy
  HOST_PATTERN = /\.myshopify\.com\z/i

  def self.uri
    url = ENV['SHOPIFY_PROXY_URL'].presence || ENV['FIXIE_URL'].presence || ENV['QUOTAGUARDSTATIC_URL'].presence
    url && URI.parse(url)
  end

  def self.shopify_host?(address) = address.to_s.match?(HOST_PATTERN)

  # Desvia o Net::HTTP.new das lojas para o proxy. Quem já pediu um proxy explícito (p_addr preenchido) é respeitado.
  module NetHttpNew
    def new(address, port = nil, p_addr = :ENV, *rest)
      proxy = ShopifyAdminProxy.uri if [:ENV, nil].include?(p_addr) && ShopifyAdminProxy.shopify_host?(address)
      return super unless proxy

      super(address, port, proxy.host, proxy.port,
            proxy.user && CGI.unescape(proxy.user), proxy.password && CGI.unescape(proxy.password))
    end
  end
end

Net::HTTP.singleton_class.prepend(ShopifyAdminProxy::NetHttpNew)
