module BuscaFrete
  # A assinatura ativa na Shopify é a fonte da verdade: `sync!` deriva plano,
  # cota e ciclo dela (chamado na volta da aprovação, no webhook e no cron).
  module Billing
    class Error < StandardError; end

    CREATE_MUTATION = <<~GQL.freeze
      mutation($name: String!, $returnUrl: URL!, $test: Boolean, $replacementBehavior: AppSubscriptionReplacementBehavior, $lineItems: [AppSubscriptionLineItemInput!]!) {
        appSubscriptionCreate(name: $name, returnUrl: $returnUrl, test: $test, replacementBehavior: $replacementBehavior, lineItems: $lineItems) {
          confirmationUrl
          userErrors { field message }
        }
      }
    GQL

    ACTIVE_QUERY = <<~GQL.freeze
      { currentAppInstallation { activeSubscriptions { id name status currentPeriodEnd createdAt } } }
    GQL

    module_function

    def subscribe(client, plan_key)
      plan = Plans.fetch(plan_key)
      downgrade = client.plan_key.present? && client.status != 'frozen' && client.quota_limit > plan[:quota]
      url = create(client, name: Plans.subscription_name(plan_key), price: plan[:price],
                           replacement: downgrade ? 'APPLY_ON_NEXT_BILLING_CYCLE' : 'APPLY_IMMEDIATELY')
      client.update!(pending_plan_key: downgrade ? plan_key.to_s : nil)
      url
    end

    def subscribe_custom(custom_plan)
      url = create(custom_plan.client, name: custom_plan.subscription_name, price: custom_plan.price_usd,
                                       replacement: 'APPLY_IMMEDIATELY')
      custom_plan.update!(confirmation_url: url)
      url
    end

    def create(client, name:, price:, replacement:)
      data = ShopifyGraphql.new(client).query(
        CREATE_MUTATION,
        name: name, returnUrl: client.admin_app_url, test: test_charge?(client), replacementBehavior: replacement,
        lineItems: [{ plan: { appRecurringPricingDetails: {
          price: { amount: BigDecimal(price.to_s).to_s('F'), currencyCode: 'USD' }, interval: 'EVERY_30_DAYS'
        } } }]
      )
      result = data['appSubscriptionCreate']
      raise Error, result['userErrors'].map { _1['message'] }.join(', ') if result['userErrors'].present?

      result['confirmationUrl']
    end

    DEV_STORE_QUERY = '{ shop { plan { partnerDevelopment } } }'.freeze

    # Confere na hora (o AfterInstallJob pode ainda não ter rodado): dev store nunca leva cobrança real.
    def test_charge?(client)
      return true if BuscaFrete.billing_test? || client.dev_store?

      dev = ShopifyGraphql.new(client).query(DEV_STORE_QUERY).dig('shop', 'plan', 'partnerDevelopment') == true
      client.update!(dev_store: true) if dev
      dev
    end

    def sync!(client)
      subs = ShopifyGraphql.new(client).query(ACTIVE_QUERY).dig('currentAppInstallation', 'activeSubscriptions')
      active = Array(subs).find { _1['status'] == 'ACTIVE' }
      active ? apply(client, active) : deactivate(client)
      client
    end

    def apply(client, sub)
      plan_key, quota = resolve_plan(client, sub['name'])
      period_end = if sub['currentPeriodEnd'].present?
                     Time.zone.parse(sub['currentPeriodEnd'])
                   else
                     Time.zone.parse(sub['createdAt']) + 30.days
                   end

      client.assign_attributes(plan_key: plan_key, quota_limit: quota, subscription_gid: sub['id'])
      if client.cycle_ends_at.nil? || period_end > client.cycle_ends_at + 1.minute
        client.assign_attributes(quotes_used: 0, cycle_started_at: Time.current, cycle_ends_at: period_end,
                                 alert_80_sent_at: nil, alert_100_sent_at: nil)
      end
      client.pending_plan_key = nil if client.pending_plan_key == plan_key
      client.status = client.quotes_used >= client.quota_limit ? 'quota_exceeded' : 'active'
      client.save!

      custom_id = custom_plan_id(sub['name'])
      client.custom_plans.where(id: custom_id).update_all(status: 'accepted') if custom_id
    end

    def resolve_plan(client, name)
      if (key = Plans.key_for_subscription_name(name))
        [key, Plans.fetch(key)[:quota]]
      elsif (custom_id = custom_plan_id(name))
        ['custom', client.custom_plans.find(custom_id).quota_limit]
      else
        raise Error, "assinatura desconhecida: #{name}"
      end
    end

    def custom_plan_id(name)
      name.to_s.start_with?(Plans::CUSTOM_PREFIX) ? name.delete_prefix(Plans::CUSTOM_PREFIX).to_i : nil
    end

    def deactivate(client)
      return if client.status == 'uninstalled'

      client.update!(status: client.plan_key.present? ? 'frozen' : 'pending_plan', subscription_gid: nil)
    end
  end
end
