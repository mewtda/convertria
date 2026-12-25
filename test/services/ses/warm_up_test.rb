require 'test_helper'

class Ses::WarmUpTest < ActiveSupport::TestCase
  setup { @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com") }

  def warm_up = Ses::WarmUp.new(@client)

  test 'a store without history starts with 200 a day' do
    assert_equal 200, warm_up.daily_limit
  end

  test 'the limit doubles the busiest of the last 30 days' do
    MessageUsage.track!(@client, 'email', 700, day: 3.days.ago.to_date)
    MessageUsage.track!(@client, 'email', 9000, day: 40.days.ago.to_date)
    assert_equal 1400, warm_up.daily_limit
  end

  test 'what is sent today counts as usage but does not raise the limit' do
    MessageUsage.track!(@client, 'email', 199)
    assert_not warm_up.limit_reached?
    MessageUsage.track!(@client, 'email', 1)
    assert warm_up.limit_reached?
    assert_equal 200, warm_up.daily_limit
  end
end
