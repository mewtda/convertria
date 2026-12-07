require 'test_helper'
require_relative '../../support/flow_test_helper'

class Flows::StatsTest < ActiveSupport::TestCase
  include FlowTestHelper

  test 'conta envios, aberturas, cliques e vendas por passo' do
    client = flow_client
    flow = flow_record(client)
    customer = Customer.create!(name: 'Ana', email: 'ana@example.com', client:, shopify_customer_id: 'x1')
    profile = CustomerProfile.create!(client:, customer:, email: 'ana@example.com', refreshed_at: Time.current)
    run = flow.runs.create!(client:, customer_profile: profile, email: 'ana@example.com', entered_at: 2.days.ago)
    flow.runs.create!(client:, email: 'b@example.com', entered_at: 2.days.ago, status: 'completed')
    sent = run.deliveries.create!(flow:, client:, step_id: 's1', channel: 'email', status: 'sent', sent_at: 2.days.ago)
    run.deliveries.create!(flow:, client:, step_id: 's2', channel: 'email', status: 'blocked')
    %w[open open click].each_with_index do |type, i|
      EmailEvent.create!(client:, source: 'flow', flow_delivery: sent, event_type: type, ses_message_id: "m#{i}",
                         occurred_at: 1.day.ago)
    end
    Order.create!(client:, customer:, shopify_order_id: 'o1', shopify_creation_date: 1.day.ago, total_price: 199.9)
    Order.create!(client:, customer:, shopify_order_id: 'o2', shopify_creation_date: 10.days.from_now, total_price: 50)

    stats = Flows::Stats.new(flow)
    assert_equal({ 'sent' => 1, 'opened' => 1, 'clicked' => 1, 'orders' => 1, 'revenue' => 199.9 }, stats.by_step['s1'])
    assert_equal({ 'active' => 1, 'completed' => 1, 'exited' => 0, 'sent' => 1, 'orders' => 1, 'revenue' => 199.9 },
                 stats.totals)
  end
end
