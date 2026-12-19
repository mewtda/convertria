module Widget
  # Favoritos da loja (bandeirinha dos cards) para a cliente logada: o tema guarda a lista no navegador e, com
  # a cliente logada, sincroniza aqui para ela reencontrar os favoritos em outro aparelho.
  # O tema manda o id da cliente assinado no Liquid (HMAC com Client#wishlist_secret); só aceito do site da loja.
  #   mode=merge   → junta a lista do navegador com a salva (primeira vez neste navegador / acabou de logar)
  #   mode=replace → a lista do navegador passa a ser a salva (a cliente favoritou ou tirou um produto)
  class WishlistController < ApplicationController
    skip_before_action :authenticate_user!, :redirect_affiliate_to_events!
    protect_from_forgery with: :null_session

    rate_limit to: 60, within: 1.minute, with: -> { head :too_many_requests }

    def sync
      client = Client.find_by(slug: params[:shop].to_s)
      return head(:not_found) unless client&.wishlist_secret.present?
      return head(:forbidden) unless client.storefront_origin?(request.origin)

      customer_id = params[:customer_id].to_s
      return head(:forbidden) unless customer_id.match?(/\A\d{1,20}\z/) && client.valid_wishlist_signature?(customer_id, params[:signature])

      wishlist = client.customer_wishlists.find_or_initialize_by(shopify_customer_id: customer_id)
      ids = CustomerWishlist.clean_ids(params[:ids])
      wishlist.product_ids = params[:mode] == 'replace' ? ids : CustomerWishlist.clean_ids(wishlist.product_ids + ids)
      wishlist.save! if wishlist.changed?
      render json: { ids: wishlist.product_ids }
    rescue ActiveRecord::RecordNotUnique
      retry
    end
  end
end
