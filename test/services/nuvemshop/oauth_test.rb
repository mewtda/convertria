require 'test_helper'

class Nuvemshop::OauthTest < ActiveSupport::TestCase
  FakeResponse = Struct.new(:code, :body)

  setup do
    @previous_secret = ENV['NUVEMSHOP_CLIENT_SECRET']
    ENV['NUVEMSHOP_CLIENT_SECRET'] = 'segredo'
  end

  teardown { ENV['NUVEMSHOP_CLIENT_SECRET'] = @previous_secret }

  test 'reads the token even though the endpoint answers JSON as text/html' do
    body = { access_token: 'tok', token_type: 'bearer', scope: 'read_orders', user_id: 3_456_789 }.to_json

    HTTParty.stub(:post, FakeResponse.new(200, body)) do
      assert_equal({ store_id: '3456789', access_token: 'tok', scope: 'read_orders' }, Nuvemshop::Oauth.exchange('code'))
    end
  end

  test 'shows the reason given by Nuvemshop when it refuses the code' do
    body = { error: 'invalid_grant', error_description: 'The authorization code has expired' }.to_json

    HTTParty.stub(:post, FakeResponse.new(200, body)) do
      error = assert_raises(Nuvemshop::Oauth::Error) { Nuvemshop::Oauth.exchange('code') }
      assert_match 'The authorization code has expired', error.message
    end
  end
end
