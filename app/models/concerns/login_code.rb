# Código de 6 dígitos da segunda etapa do login.
module LoginCode
  extend ActiveSupport::Concern

  class DeliveryError < StandardError; end

  DIGITS = 6
  TTL = 10.minutes
  MAX_ATTEMPTS = 5
  RESEND_INTERVAL = 1.minute
  MAX_SENDS = 5
  SEND_WINDOW = 1.hour

  def self.enabled? = ENV['TWO_STEP_LOGIN_ENABLED'] == 'true'

  def login_code_required? = LoginCode.enabled? && !two_step_exempt?

  # :sent, :recent (já saiu um código há menos de 1 minuto) ou :limited (limite por hora).
  def deliver_login_code
    code = nil
    status = with_lock do
      next :recent if login_code_digest? && login_code_sent_at > RESEND_INTERVAL.ago

      new_window = login_code_window_started_at.nil? || login_code_window_started_at <= SEND_WINDOW.ago
      next :limited if !new_window && login_code_sends >= MAX_SENDS

      code = SecureRandom.random_number(10**DIGITS).to_s.rjust(DIGITS, '0')
      update_columns(login_code_digest: digest_login_code(code), login_code_sent_at: Time.current, login_code_attempts: 0,
                     login_code_sends: new_window ? 1 : login_code_sends + 1,
                     login_code_window_started_at: new_window ? Time.current : login_code_window_started_at)
      :sent
    end
    send_login_code(code) if code
    status
  end

  # :ok, :invalid, :expired ou :exhausted. O código certo só vale uma vez.
  def verify_login_code(code)
    with_lock do
      next :expired if !login_code_digest? || login_code_sent_at <= TTL.ago
      next :exhausted if login_code_attempts >= MAX_ATTEMPTS

      if Devise.secure_compare(login_code_digest, digest_login_code(code.to_s.gsub(/\D/, '')))
        update_columns(login_code_digest: nil, login_code_attempts: 0, login_code_sends: 0, login_code_window_started_at: nil)
        :ok
      else
        update_columns(login_code_attempts: login_code_attempts + 1)
        login_code_attempts >= MAX_ATTEMPTS ? :exhausted : :invalid
      end
    end
  end

  private

  # HMAC com a chave do app: um hash simples de 6 dígitos seria revertido em instantes.
  def digest_login_code(code) = Devise.token_generator.digest(self.class, :"login_code_#{id}", code)

  def send_login_code(code)
    AccountMailer.login_code(self, code).deliver_now
  rescue StandardError => e
    # Sem isto, a pessoa ficaria esperando um código que nunca saiu.
    update_columns(login_code_digest: nil)
    Rails.logger.error("[login_code] falha no envio para o usuário #{id}: #{e.class}")
    raise DeliveryError
  end
end
