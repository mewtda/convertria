# Link do botão da mensagem de recuperação de carrinho (API Oficial): /carrinho/:slug.
# Leva para o checkout abandonado na loja e, se a mensagem levou cupom, passa antes por /discount/CUPOM
# da Shopify, que aplica o cupom e segue para o checkout. Registra os cliques no checkout.
#
# Segurança: a página é pública e o checkout da Shopify mostra os dados de quem abandonou, então
# - o destino vem só do link de recuperação que a Shopify devolveu (nunca de parâmetro do pedido);
# - o link expira LINK_TTL depois do envio (ou do checkout), e daí vai para o site da loja;
# - cada IP tem um limite de acessos por minuto, contra quem tenta adivinhar slugs;
# - slug desconhecido vai para o endereço fixo do painel (não para o Host do pedido);
# - no domínio de links de uma loja (Client#cart_link_domain, ex.: link.fernandafarah.com.br) só valem os
#   checkouts daquela loja, e o que não vale vai para o site dela (o domínio vem do banco, nunca do pedido).
class CartRecoveryLinksController < ApplicationController
  LINK_TTL = 15.days
  FALLBACK_URL = ENV.fetch('APP_URL', 'https://www.mewtda.com.br/')
  RATE_LIMIT_STORE =
    if ENV['REDIS_URL'].present?
      ActiveSupport::Cache::RedisCacheStore.new(**sidekiq_redis_config, namespace: 'cart-links')
    else
      ActiveSupport::Cache::MemoryStore.new
    end

  skip_before_action :authenticate_user!, :redirect_affiliate_to_events!
  rate_limit to: 30, within: 1.minute, store: RATE_LIMIT_STORE, with: -> { head :too_many_requests }

  def show
    link_client = Client.find_by(cart_link_domain: request.host.to_s.downcase)
    checkout = (link_client&.abandoned_checkouts || AbandonedCheckout).find_by(slug: params[:slug].to_s)
    return redirect_to(link_client&.site_url.presence || FALLBACK_URL, allow_other_host: true) unless checkout

    site = checkout.client&.site_url.presence || FALLBACK_URL
    return redirect_to(site, allow_other_host: true) if expired?(checkout)

    track_click(checkout)
    redirect_to(self.class.target_url(checkout) || site, allow_other_host: true)
  end

  def self.target_url(checkout)
    uri = URI.parse(checkout.recovery_url.to_s)
    return unless uri.is_a?(URI::HTTP) && uri.host.present?

    code = checkout.first_coupon_code.presence
    return uri.to_s unless code

    "#{uri.scheme}://#{uri.host}/discount/#{ERB::Util.url_encode(code)}?redirect=#{CGI.escape(uri.request_uri)}"
  rescue URI::InvalidURIError
    nil
  end

  private

  def expired?(checkout)
    sent_at = checkout.first_notified_at || checkout.checkout_created_at
    sent_at.nil? || sent_at < LINK_TTL.ago
  end

  # HEAD não conta (pré-visualização de link); o contador sobe direto no banco, sem corrida entre cliques.
  def track_click(checkout)
    return if request.head?

    now = Time.current
    AbandonedCheckout.where(id: checkout.id).update_all(
      ['link_clicks = link_clicks + 1, link_last_clicked_at = ?, link_first_clicked_at = COALESCE(link_first_clicked_at, ?)', now, now]
    )
  end
end
