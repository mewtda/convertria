# Envio de e-mails transacionais por apps de fora (ex.: o portal de assinaturas da Mushin).
# Sai pelo SES com o domínio do cliente (ou o domínio compartilhado do CRM enquanto o dele
# não estiver verificado) e cada envio conta no uso de e-mails do cliente, para a cobrança.
class Integrations::EmailsController < IntegrationController
  NOT_SENT = 'Não enviado: domínio sem verificação, destinatário bloqueado ou limite diário atingido'.freeze

  def create
    missing = %i[to subject html_body].select { |key| email[key].blank? }
    return render json: { error: "Faltando: #{missing.join(', ')}" }, status: :unprocessable_entity if missing.any?

    if deliver
      render json: { sent: true }, status: :accepted
    else
      render json: { sent: false, error: NOT_SENT }, status: :unprocessable_entity
    end
  end

  private

  def email
    @email ||= params.require(:email).permit(:to, :subject, :html_body, :text_body)
  end

  def deliver
    Ses::SendEmailService.new(current_integration.client, shared: true).call(
      to: email[:to], subject: email[:subject], html_body: email[:html_body], text_body: email[:text_body].presence
    )
  end
end
