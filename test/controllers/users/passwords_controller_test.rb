require 'test_helper'

class PasswordRecoveryTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @user = User.create!(name: 'Ana', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123', profile_id: Profile::USER)
    ActionMailer::Base.deliveries.clear
  end

  def deliveries = ActionMailer::Base.deliveries
  def request_link(email = @user.email) = post(user_password_path, params: { user: { email: } })
  def token = deliveries.last.text_part.decoded[/reset_password_token=([\w-]+)/, 1]

  def change_password(value, confirmation = value)
    put user_password_path, params: { user: { reset_password_token: token, password: value, password_confirmation: confirmation } }
  end

  test 'the login links to the recovery screen' do
    get new_user_session_path
    assert_select "a[href='#{new_user_password_path}']"
    get new_user_password_path
    assert_response :success
  end

  test 'known and unknown e-mails get the same answer and only one message goes out' do
    request_link
    known = flash[:notice]
    request_link
    request_link('ninguem@example.com')

    assert_redirected_to new_user_session_path
    assert_equal known, flash[:notice]
    assert_equal [@user.email], deliveries.flat_map(&:to)
  end

  test 'the link changes the password without opening a session' do
    request_link
    get edit_user_password_path(reset_password_token: token)
    assert_response :success
    change_password('nova-senha-1')

    assert_redirected_to new_user_session_path
    assert @user.reload.valid_password?('nova-senha-1')
    assert_not request.env['warden'].authenticated?(:user)
  end

  test 'mismatched and expired attempts keep the old password' do
    request_link
    change_password('nova-senha-1', 'diferente')
    assert_response :unprocessable_entity
    assert_select '.lp__errors li'

    travel(61.minutes) { change_password('nova-senha-1') }
    assert @user.reload.valid_password?('password123')
  end
end
