module Ses
  class DomainIdentityService
    MAIL_FROM_PREFIX = 'envio'.freeze
    FAILED_DKIM_STATUSES = %w[FAILED TEMPORARY_FAILURE].freeze

    def initialize(client, ses: Aws::SESV2::Client.new)
      @client = client
      @ses = ses
    end

    def register!(domain)
      client.update!(email_sending_domain: domain, ses_dkim_tokens: dkim_tokens_for(domain),
                     ses_verification_status: 'pending', ses_verified_at: nil)
      configure_mail_from
    end

    def refresh_status!
      identity = ses.get_email_identity(email_identity: client.email_sending_domain)
      configure_mail_from if identity.mail_from_attributes&.mail_from_domain.blank?
      status = status_from(identity)
      client.update!(ses_verification_status: status, ses_verified_at: verified_at_for(status))
      status
    end

    private

    attr_reader :client, :ses

    # MAIL FROM no domínio da loja alinha o SPF (além do DKIM). Enquanto o DNS não estiver pronto, a AWS segue
    # usando o endereço dela, então nada para de ser enviado. Sem a permissão na AWS, só fica sem o alinhamento.
    def configure_mail_from
      ses.put_email_identity_mail_from_attributes(
        email_identity: client.email_sending_domain, mail_from_domain: client.mail_from_domain,
        behavior_on_mx_failure: 'USE_DEFAULT_VALUE'
      )
    rescue Aws::Errors::ServiceError => e
      Rails.logger.warn("[Ses::DomainIdentity] MAIL FROM de #{client.email_sending_domain}: #{e.class} #{e.message}")
    end

    def dkim_tokens_for(domain)
      ses.create_email_identity(email_identity: domain).dkim_attributes.tokens
    rescue Aws::SESV2::Errors::AlreadyExistsException
      ses.get_email_identity(email_identity: domain).dkim_attributes.tokens
    end

    def status_from(identity)
      return 'verified' if identity.verified_for_sending_status
      return 'failed' if identity.dkim_attributes.status.in?(FAILED_DKIM_STATUSES)

      'pending'
    end

    def verified_at_for(status)
      client.ses_verified_at || Time.current if status == 'verified'
    end
  end
end
