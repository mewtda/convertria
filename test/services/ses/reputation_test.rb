require 'test_helper'

class Ses::ReputationTest < ActiveSupport::TestCase
  setup { @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com") }

  def events(type, amount, bounce_type: nil, at: 1.hour.ago)
    now = Time.current
    EmailEvent.insert_all(Array.new(amount) do
      { client_id: @client.id, source: 'campaign', event_type: type, bounce_type:, ses_message_id: SecureRandom.uuid,
        occurred_at: at, created_at: now }
    end)
  end

  def reason = Ses::Reputation.new(@client).pause_reason

  test 'pauses when permanent bounces reach 5 percent' do
    events('delivery', 95)
    events('bounce', 5, bounce_type: 'permanent')
    assert_match 'não existem', reason
  end

  test 'transient bounces do not pause' do
    events('delivery', 95)
    events('bounce', 20, bounce_type: 'transient')
    assert_nil reason
  end

  test 'pauses when complaints reach 0.3 percent' do
    events('delivery', 600)
    events('complaint', 2)
    assert_match 'spam', reason
  end

  test 'a single complaint does not pause a small store' do
    events('delivery', 100)
    events('complaint', 1)
    assert_nil reason
  end

  test 'too few sends are not judged' do
    events('delivery', 10)
    events('bounce', 5, bounce_type: 'permanent')
    assert_nil reason
  end

  test 'events older than the window no longer count' do
    events('delivery', 95, at: 8.days.ago)
    events('bounce', 30, bounce_type: 'permanent', at: 8.days.ago)
    assert_nil reason
  end
end
