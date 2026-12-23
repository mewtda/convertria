# E-mails de acesso à conta (recuperação de senha e código de login).
class AccountMailer < Devise::Mailer
  layout 'account_mailer'

  if Rails.env.production?
    add_delivery_method :ses, Ses::MailDelivery
    self.delivery_method = :ses
  end

  def reset_password_instructions(record, token, opts = {})
    super(record, token, opts.merge(subject: 'Redefina sua senha da Convertria'))
  end

  def login_code(user, code)
    @user = user
    @code = code
    mail(to: user.email, from: Devise.mailer_sender, subject: 'Seu código de acesso à Convertria')
  end
end
