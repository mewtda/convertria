require 'test_helper'

class AccountMailerTest < ActionMailer::TestCase
  class FakeSes
    attr_reader :params

    def send_email(params) = @params = params
  end

  test 'the code goes out from the Convertria address, in HTML and text' do
    mail = AccountMailer.login_code(User.new(email: 'ana@example.com'), '012345')

    assert_equal ['naoresponda@convertria.com.br'], mail.from
    assert_includes mail.html_part.decoded, '012345'
    assert_includes mail.text_part.decoded, '012345'
  end

  test 'SES receives sender, recipient, subject and both bodies' do
    ses = FakeSes.new
    Ses::MailDelivery.new(client: ses).deliver!(AccountMailer.login_code(User.new(email: 'ana@example.com'), '012345').message)

    assert_equal 'Convertria <naoresponda@convertria.com.br>', ses.params[:from_email_address]
    assert_equal ['ana@example.com'], ses.params[:destination][:to_addresses]
    simple = ses.params[:content][:simple]
    assert_equal 'Seu código de acesso à Convertria', simple[:subject][:data]
    assert_includes simple[:body][:html][:data], '012345'
    assert_includes simple[:body][:text][:data], 'código'
  end
end
