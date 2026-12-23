module Users
  class PasswordsController < Devise::PasswordsController
    RESEND_INTERVAL = 1.minute

    # A resposta é sempre a mesma, exista ou não o e-mail.
    def create
      send_instructions(params.dig(:user, :email).to_s)
      redirect_to new_user_session_path, notice: I18n.t('devise.passwords.send_paranoid_instructions'), status: :see_other
    end

    private

    def send_instructions(email)
      user = User.find_for_database_authentication(email:)
      return if user.nil? || user.reset_password_sent_at&.after?(RESEND_INTERVAL.ago)

      user.send_reset_password_instructions
    rescue StandardError => e
      user&.update_columns(reset_password_token: nil, reset_password_sent_at: nil)
      Rails.logger.error("[reset_password] falha no envio para o usuário #{user&.id}: #{e.class}")
    end
  end
end
