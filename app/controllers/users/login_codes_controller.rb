module Users
  # Segunda etapa do login: confere o código enviado por e-mail.
  class LoginCodesController < ApplicationController
    include TwoStepLogin

    skip_before_action :authenticate_user!
    before_action :require_pending_login

    ERRORS = {
      invalid: 'Código incorreto. Confira e tente de novo.',
      expired: 'Este código venceu. Peça um novo.',
      exhausted: 'Muitas tentativas com este código. Peça um novo.'
    }.freeze

    def show; end

    def create
      result = @user.verify_login_code(params[:otp_code])
      if result == :ok
        trust_device(@user) if params[:trust_device] == '1'
        return complete_login(@user, remember: session[:pending_login]['remember'])
      end

      flash.now[:alert] = ERRORS.fetch(result)
      render :show, status: :unprocessable_entity
    end

    def resend
      redirect_to user_login_code_path, **deliver_code_flash(@user), status: :see_other
    rescue LoginCode::DeliveryError
      redirect_to user_login_code_path, alert: 'Não conseguimos enviar o código agora. Tente de novo em instantes.', status: :see_other
    end

    private

    def require_pending_login
      return redirect_to(crm_path) if user_signed_in?

      @user = pending_login_user
      return if @user

      session.delete(:pending_login)
      redirect_to new_user_session_path, alert: 'Entre com seu e-mail e senha para continuar.', status: :see_other
    end
  end
end
