module OrderConfirmations
  # Inscreve o e-mail do cliente do pedido no marketing da Shopify, se ainda não estiver inscrito.
  # Devolve 'subscribed', 'already' ou 'no_email'; levanta erro quando a Shopify recusa.
  class Newsletter
    class Error < StandardError; end

    def initialize(delivery, shopify: Shopify::Client.new(delivery.client))
      @delivery = delivery
      @shopify = shopify
    end

    def call
      customer = fetch_customer
      return 'no_email' if customer.nil? || customer['email'].blank?

      already = customer.dig('emailMarketingConsent', 'marketingState') == 'SUBSCRIBED'
      update_consent(customer['id']) unless already
      mark_locally(customer)
      already ? 'already' : 'subscribed'
    end

    private

    def fetch_customer
      id = "gid://shopify/Order/#{@delivery.shopify_order_id}"
      @shopify.query("{ order(id: #{id.to_json}) { customer { id email emailMarketingConsent { marketingState } } } }")
              .dig('order', 'customer')
    end

    def update_consent(customer_id)
      payload = @shopify.query(<<~GRAPHQL)['customerEmailMarketingConsentUpdate']
        mutation {
          customerEmailMarketingConsentUpdate(input: {
            customerId: #{customer_id.to_json},
            emailMarketingConsent: {
              marketingState: SUBSCRIBED, marketingOptInLevel: SINGLE_OPT_IN, consentUpdatedAt: #{@delivery.clicked_at.utc.iso8601.to_json}
            }
          }) { userErrors { field message } }
        }
      GRAPHQL
      errors = Array(payload&.dig('userErrors'))
      raise Error, (errors.pluck('message').join('; ').presence || 'A Shopify não confirmou a inscrição') if payload.nil? || errors.any?
    end

    # O pedido novo vale mais que um descadastro antigo feito pela própria pessoa. Bounce, spam e bloqueio manual ficam.
    def mark_locally(customer)
      email = customer['email']
      EmailSuppression.where(client: @delivery.client, email: EmailSuppression.normalize_value_for(:email, email),
                             source: 'unsubscribe_link', created_at: ..@delivery.clicked_at).destroy_all
      Customer.where(shopify_customer_id: customer['id'].split('/').last).update_all(email_marketing_state: 'subscribed')
    end
  end
end
