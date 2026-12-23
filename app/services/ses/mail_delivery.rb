module Ses
  # Entrega do Action Mailer pelo Amazon SES, com as mesmas credenciais dos demais envios do CRM.
  class MailDelivery
    attr_reader :settings

    def initialize(settings = {})
      @settings = settings
    end

    def deliver!(mail)
      client.send_email(
        from_email_address: mail[:from].encoded.sub(/\AFrom:\s*/i, '').strip,
        destination: { to_addresses: mail.to },
        content: { simple: { subject: { data: mail.subject, charset: 'UTF-8' }, body: body(mail) } }
      )
    end

    private

    def client = settings[:client] || Aws::SESV2::Client.new

    def body(mail)
      { html: part(mail.html_part || (mail unless mail.multipart?)), text: part(mail.text_part) }.compact
    end

    def part(content)
      { data: content.decoded, charset: 'UTF-8' } if content
    end
  end
end
