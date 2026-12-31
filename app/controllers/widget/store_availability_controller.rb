module Widget
  # "Consultar disponibilidade em loja" na página de produto (CustomAutomations::StoreAvailability).
  class StoreAvailabilityController < ApplicationController
    skip_before_action :authenticate_user!, :redirect_affiliate_to_events!

    rate_limit to: 60, within: 1.minute, with: -> { head :too_many_requests }

    def show
      product_id = params[:product_id].to_s[/\A\d{1,20}\z/]
      availability = CustomAutomations::StoreAvailability.for_shop(params[:shop])
      return head(:not_found) unless product_id && availability
      # Há navegador que não manda o Origin; nesse caso vale o Referer.
      return head(:forbidden) unless availability.client.storefront_origin?(request.origin.presence || request.referer)

      render json: availability.enabled? ? availability.payload(product_id) : { active: false }
    end
  end
end
