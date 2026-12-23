# Estado do login entre a senha e o código, e o cookie de dispositivo confiável.
module TwoStepLogin
  extend ActiveSupport::Concern

  PENDING_TTL = 30.minutes
  TRUST_TTL = 30.days

  private

  def start_pending_login(user, remember:)
    session[:pending_login] = { 'user_id' => user.id, 'salt' => user.authenticatable_salt,
                                'remember' => remember, 'at' => Time.current.to_i }
  end

  def pending_login_user
    pending = session[:pending_login]
    return if pending.blank? || pending['at'].to_i < PENDING_TTL.ago.to_i

    user = User.find_by(id: pending['user_id'])
    # A senha mudou no meio do caminho: a primeira etapa deixa de valer.
    user if user && Devise.secure_compare(user.authenticatable_salt, pending['salt'])
  end

  def complete_login(user, remember:)
    session.delete(:pending_login)
    user.remember_me = remember
    sign_in(:user, user)
    redirect_to after_sign_in_path_for(user), notice: I18n.t('devise.sessions.signed_in'), status: :see_other
  end

  # O salt muda junto com a senha, então trocar a senha cancela todos os dispositivos.
  def trust_device(user)
    cookies.encrypted[trusted_device_key(user)] = {
      value: user.authenticatable_salt, expires: TRUST_TTL, httponly: true, same_site: :lax, secure: request.ssl?
    }
  end

  def trusted_device?(user)
    Devise.secure_compare(cookies.encrypted[trusted_device_key(user)].to_s, user.authenticatable_salt)
  end

  def trusted_device_key(user) = "trusted_device_#{user.id}"

  def deliver_code_flash(user)
    case user.deliver_login_code
    when :sent then { notice: 'Enviamos um código para o seu e-mail.' }
    when :recent then { notice: 'Já enviamos um código há instantes. Confira seu e-mail ou aguarde 1 minuto para pedir outro.' }
    when :limited then { alert: 'Você pediu muitos códigos. Aguarde 1 hora para receber outro.' }
    end
  end
end
