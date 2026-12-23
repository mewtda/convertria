module Users
  class SessionsController < Devise::SessionsController
    include TwoStepLogin

    # Com os parâmetros liberados, qualquer `user_signed_in?` (há um no ApplicationController) abriria a
    # sessão só com a senha, antes do código. Aqui a senha é conferida à mão.
    skip_before_action :allow_params_authentication!, only: :create

    def create
      user = authenticated_user
      return reject_credentials unless user

      remember = Devise::TRUE_VALUES.include?(credentials[:remember_me])
      return complete_login(user, remember:) if !user.login_code_required? || trusted_device?(user)

      message = deliver_code_flash(user)
      start_pending_login(user, remember:)
      redirect_to user_login_code_path, **message, status: :see_other
    rescue LoginCode::DeliveryError
      redirect_to new_user_session_path, alert: 'Não conseguimos enviar o código agora. Tente de novo em instantes.', status: :see_other
    end

    private

    def credentials
      @credentials ||= params.fetch(:user, {}).permit(:email, :password, :remember_me)
    end

    def authenticated_user
      user = User.find_for_database_authentication(email: credentials[:email].to_s)
      unless user
        User.new(password: credentials[:password].to_s) # mesmo custo de bcrypt quando o e-mail não existe
        return
      end

      user if user.valid_password?(credentials[:password].to_s)
    end

    def reject_credentials
      flash.now[:alert] = I18n.t('devise.failure.invalid')
      self.resource = User.new(email: credentials[:email])
      render :new, status: :unprocessable_entity
    end
  end
end
