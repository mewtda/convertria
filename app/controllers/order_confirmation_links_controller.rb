# Botão "Quero saber das novidades" da mensagem de pedido confirmado: /novidades/:slug. Registra o clique, inscreve
# o e-mail do pedido nas novidades da loja (em segundo plano) e leva para o site. Link público: o destino vem só do
# banco, o slug é aleatório, expira e cada IP tem limite de acessos. Nenhum dado do cliente aparece aqui.
class OrderConfirmationLinksController < ApplicationController
  LINK_TTL = 60.days
  # Celulares da marca Cubot e o navegador de dentro do WhatsApp são pessoas; "WhatsApp/2..." no começo é a prévia.
  BOTS = %r{(?<!cu)bot|crawler|spider|preview|facebookexternalhit|\AWhatsApp/}i

  skip_before_action :authenticate_user!, :redirect_affiliate_to_events!
  rate_limit to: 30, within: 1.minute, store: CartRecoveryLinksController::RATE_LIMIT_STORE, with: -> { head :too_many_requests }

  def show
    link_client = Client.find_by(cart_link_domain: request.host.to_s.downcase)
    delivery = (link_client&.order_confirmation_deliveries || OrderConfirmationDelivery).find_by(slug: params[:slug].to_s)
    register_click(delivery) if delivery && person? && (delivery.sent_at || delivery.created_at) > LINK_TTL.ago

    site = (delivery&.client || link_client)&.site_url.presence || CartRecoveryLinksController::FALLBACK_URL
    redirect_to site, allow_other_host: true
  end

  private

  # Pré-visualização de link não é uma pessoa pedindo para receber novidades.
  def person? = !request.head? && !request.user_agent.to_s.match?(BOTS)

  def register_click(delivery)
    OrderConfirmationDelivery.where(id: delivery.id).update_all(
      ['link_clicks = link_clicks + 1, clicked_at = COALESCE(clicked_at, ?)', Time.current]
    )
    first = OrderConfirmationDelivery.where(id: delivery.id, newsletter_status: nil).update_all(newsletter_status: 'pending')
    OrderConfirmations::SubscribeJob.perform_later(delivery.id) if first == 1
  end
end
