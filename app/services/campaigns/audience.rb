module Campaigns
  # Quem recebe uma mensagem da campanha, a partir da união dos segmentos escolhidos.
  # E-mail: inscritos em marketing fora da lista de recusa. Quem não aceitou promoções só entra quando a
  # loja confirma isso na revisão da campanha (include_not_subscribed).
  # WhatsApp: perfis com telefone válido, sem repetir o mesmo número.
  class Audience
    Result = Struct.new(:total, :without_email, :suppressed, :recipients, :subscribed, :not_subscribed,
                        :without_phone, :cost, :daily_limit, :used_today, keyword_init: true)

    def self.for_campaign(campaign, channel:)
      new(campaign.client, campaign.segments.to_a, channel:, include_not_subscribed: campaign.acknowledged_not_subscribed.present?)
    end

    def initialize(client, segments, channel: 'email', include_not_subscribed: false)
      @include_not_subscribed = include_not_subscribed
      @client = client
      @segments = Array(segments).compact
      @channel = channel.to_s
    end

    def call
      base = { daily_limit: usage.daily_limit(@channel), used_today: usage.today(@channel) }
      return Result.new(**whatsapp_counts, cost: 0, **base) if whatsapp?

      Result.new(**email_counts, cost:, **base)
    end

    # Perfis que de fato recebem (base do envio em lote), sem repetir perfil.
    def recipients_scope
      return profiles.where.not(phone: [nil, '']) if whatsapp?

      @include_not_subscribed ? reachable_by_email : subscribers
    end

    # Cada destinatário uma vez: |perfil, endereço| — e-mail em minúsculas ou telefone normalizado (+55...).
    def each_recipient
      seen = Set.new
      recipients_scope.order(:id).find_each do |profile|
        address = address_for(profile)
        next if address.nil? || !seen.add?(address)

        yield profile, address
      end
    end

    # Todo mundo dos segmentos escolhidos, tenha ou não e-mail/celular.
    def segment_profiles = profiles

    private

    attr_reader :client, :segments

    def whatsapp? = @channel == 'whatsapp'

    def usage = @usage ||= Billing::Usage.new(client)

    def profiles
      return CustomerProfile.none if segments.empty?

      ids = segments.map { |segment| "customer_profiles.id IN (#{segment.profiles.reselect('customer_profiles.id').to_sql})" }
      CustomerProfile.where(client_id: client.id).where(ids.join(' OR '))
    end

    def address_for(profile)
      whatsapp? ? Whatsapp::Phone.normalize(profile.phone) : profile.email.to_s.strip.downcase.presence
    end

    def reachable_by_email = with_email.where.not(suppressed_sql)
    def subscribers = reachable_by_email.where(email_marketing_state: 'subscribed')
    def with_email = profiles.where.not(email: [nil, ''])

    def suppressed_sql
      Arel.sql('EXISTS (SELECT 1 FROM email_suppressions es WHERE es.client_id = customer_profiles.client_id ' \
               'AND es.email = customer_profiles.email)')
    end

    def email_counts
      total = profiles.count
      with_mail = with_email.count
      reachable = reachable_by_email.count
      subscribed = subscribers.count
      { total:, without_email: total - with_mail, suppressed: with_mail - reachable,
        recipients: @include_not_subscribed ? reachable : subscribed, subscribed:, not_subscribed: reachable - subscribed }
    end

    def whatsapp_counts
      total = profiles.count
      numbers = recipients_scope.pluck(:phone).filter_map { |phone| Whatsapp::Phone.normalize(phone) }
      unique = numbers.uniq.size
      { total:, without_phone: total - numbers.size, recipients: unique }
    end

    def cost
      recipients_scope.count * Billing::Invoice::EMAIL_PRICE_PER_THOUSAND / 1000
    end
  end
end
