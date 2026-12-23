require 'test_helper'

class TwoStepLoginTest < ActionDispatch::IntegrationTest
  PASSWORD = 'password123'.freeze

  setup do
    ENV['TWO_STEP_LOGIN_ENABLED'] = 'true'
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @user = User.create!(name: 'Ana', email: "u-#{SecureRandom.hex(4)}@example.com", password: PASSWORD, profile_id: Profile::USER)
    ActionMailer::Base.deliveries.clear
  end

  teardown { ENV.delete('TWO_STEP_LOGIN_ENABLED') }

  def login(password: PASSWORD, remember: '0')
    post user_session_path, params: { user: { email: @user.email, password:, remember_me: remember } }
  end

  def deliveries = ActionMailer::Base.deliveries
  def sent_code = deliveries.last.text_part.decoded[/\b\d{6}\b/]
  def wrong_code = sent_code == '000000' ? '111111' : '000000'
  def signed_in? = request.env['warden'].authenticated?(:user)

  test 'the password alone opens no session and leaves no remember cookie' do
    login(remember: '1')

    assert_redirected_to user_login_code_path
    assert_not signed_in?
    assert cookies['remember_user_token'].blank?
    get crm_path
    assert_redirected_to new_user_session_path
  end

  test 'the right code signs in, keeps remember me and works only once' do
    login(remember: '1')
    code = sent_code
    post user_login_code_path, params: { otp_code: code }

    assert_redirected_to crm_path
    assert signed_in?
    assert cookies['remember_user_token'].present?
    assert_equal :expired, @user.reload.verify_login_code(code)
  end

  test 'the code screen renders and is unreachable without the password' do
    get user_login_code_path
    assert_redirected_to new_user_session_path

    login
    get user_login_code_path
    assert_response :success
    assert_select 'input[name=otp_code][autocomplete=one-time-code]'
  end

  test 'five wrong attempts burn the code' do
    login
    code = sent_code
    5.times { post user_login_code_path, params: { otp_code: wrong_code } }
    assert_response :unprocessable_entity
    post user_login_code_path, params: { otp_code: code }

    assert_not signed_in?
  end

  test 'the code expires after 10 minutes' do
    login
    code = sent_code
    travel 11.minutes do
      post user_login_code_path, params: { otp_code: code }
      assert_response :unprocessable_entity
      assert_not signed_in?
    end
  end

  test 'resend waits one minute and stops at five an hour' do
    login
    post resend_user_login_code_path
    assert_equal 1, deliveries.size

    freeze_time
    6.times do
      travel 61.seconds
      post resend_user_login_code_path
    end
    assert_equal 5, deliveries.size
  end

  test 'a trusted device skips the code until the password changes' do
    login
    post user_login_code_path, params: { otp_code: sent_code, trust_device: '1' }
    get destroy_user_session_path
    login
    assert_redirected_to crm_path
    assert_equal 1, deliveries.size

    get destroy_user_session_path
    @user.reload.update!(password: 'outra-senha-1')
    login(password: 'outra-senha-1')
    assert_redirected_to user_login_code_path
  end

  test 'changing the password voids a pending login' do
    login
    code = sent_code
    @user.reload.update!(password: 'outra-senha-1')
    post user_login_code_path, params: { otp_code: code }

    assert_redirected_to new_user_session_path
    assert_not signed_in?
  end

  test 'exempt users and a disabled flag go straight in' do
    @user.update!(two_step_exempt: true)
    login
    assert_redirected_to crm_path
    get destroy_user_session_path

    @user.update!(two_step_exempt: false)
    ENV.delete('TWO_STEP_LOGIN_ENABLED')
    login
    assert_redirected_to crm_path
    assert_empty deliveries
  end

  test 'wrong password and unknown e-mail get the same answer' do
    login(password: 'errada')
    assert_response :unprocessable_entity
    message = css_select('.crm-alert__message').text
    post user_session_path, params: { user: { email: 'ninguem@example.com', password: 'errada' } }

    assert_response :unprocessable_entity
    assert_equal message, css_select('.crm-alert__message').text
    assert_empty deliveries
  end

  test 'a delivery failure is reported and does not block the next try' do
    failing = Object.new
    def failing.deliver_now = raise('SES fora')
    AccountMailer.stub(:login_code, failing) { login }
    assert_redirected_to new_user_session_path

    login
    assert_redirected_to user_login_code_path
    assert_equal 1, deliveries.size
  end
end
