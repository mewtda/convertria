require 'test_helper'

class CartRecovery::ReportTest < ActiveSupport::TestCase
  def setup
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
  end

  def report(from: 30.days.ago, to: Time.current) = CartRecovery::Report.new(@client, from:, to:)

  def checkout(at: 2.days.ago, **attrs)
    @client.abandoned_checkouts.create!({ shopify_checkout_id: SecureRandom.hex(6), total_price: 100,
                                          checkout_created_at: at }.merge(attrs))
  end

  def order(at:, customer:, total: 120, client: @client, **attrs)
    Order.create!({ client:, customer:, shopify_order_id: SecureRandom.hex(6), shopify_order_number: '#1001',
                    shopify_creation_date: at, total_price: total }.merge(attrs))
  end

  def customer(**attrs) = Customer.create!({ name: 'Maria Silva', shopify_customer_id: SecureRandom.hex(6) }.merge(attrs))

  test 'compra depois da mensagem conta como recuperada, casando pelo telefone sem o 9 e o +55' do
    sent = checkout(phone: '(16) 99199-7608', first_notified_at: 47.hours.ago, whatsapp_provider: 'cloud',
                    whatsapp_status: 'read', first_coupon_code: 'VOLTA10')
    order(at: 40.hours.ago, customer: customer(phone: '+55 16 9199-7608'), total: 150, discount_code: 'volta10')

    row = report.rows.find { |r| r.checkout == sent }
    summary = report.summary

    assert_equal 'converted', row.stage
    assert row.coupon_used?
    assert_equal 1, summary[:converted]
    assert_equal BigDecimal('150'), summary[:recovered_total]
    assert_equal 1, summary[:coupon_used]
    assert_equal 100.0, summary[:conversion_rate]
    assert_equal 7.0, summary[:median_hours_to_buy]
  end

  test 'receita recuperada separada entre quem usou o cupom e quem não usou' do
    with = checkout(phone: '11 98888-0001', first_notified_at: 47.hours.ago, whatsapp_provider: 'cloud',
                    first_coupon_code: 'VOLTA10', total_price: 200)
    without = checkout(phone: '11 98888-0002', first_notified_at: 47.hours.ago, whatsapp_provider: 'cloud',
                       first_coupon_code: 'VOLTA10', total_price: 300)
    order(at: 40.hours.ago, customer: customer(phone: '11 98888-0001'), total: 150, discount_code: 'VOLTA10')
    order(at: 40.hours.ago, customer: customer(phone: '11 98888-0002'), total: 100)

    summary = report.summary

    assert_equal [with, without].map(&:id).sort, report.rows.select(&:converted?).map { |r| r.checkout.id }.sort
    assert_equal BigDecimal('250'), summary[:recovered_total]
    assert_equal 1, summary[:coupon_used]
    assert_equal BigDecimal('150'), summary[:coupon_total]
    assert_equal 30.0, summary[:coupon_recovery_rate]
    assert_equal 1, summary[:no_coupon]
    assert_equal BigDecimal('100'), summary[:no_coupon_total]
    assert_equal 20.0, summary[:no_coupon_recovery_rate]
    assert_equal 50.0, summary[:recovery_rate]
  end

  test 'compra antes da mensagem, sem mensagem ou fora da janela não conta como recuperada' do
    before = checkout(email: 'a@example.com', first_notified_at: 1.day.ago, whatsapp_provider: 'cloud')
    order(at: 47.hours.ago, customer: customer(email: 'A@example.com'))
    late = checkout(at: 20.days.ago, email: 'b@example.com', phone: '+5511900000001', first_notified_at: 20.days.ago)
    order(at: 10.days.ago, customer: customer(email: 'b@example.com'))
    other_store = checkout(email: 'c@example.com', phone: '+5511900000002', first_notified_at: 2.days.ago)
    other = Client.create!(name: 'Outra', email: "o-#{SecureRandom.hex(4)}@example.com")
    order(at: 1.day.ago, customer: customer(email: 'c@example.com'), client: other)
    cancelled = checkout(email: 'd@example.com', phone: '+5511900000003', first_notified_at: 2.days.ago)
    order(at: 1.day.ago, customer: customer(email: 'd@example.com'), cancelled_at: Time.current)

    stages = report.rows.to_h { |r| [r.checkout, r.stage] }

    assert_equal 'organic', stages[before]
    assert_equal 'sent', stages[late]
    assert_equal 'sent', stages[other_store]
    assert_equal 'sent', stages[cancelled]
    assert_equal 0, report.summary[:converted]
    assert_equal 1, report.summary[:organic]
  end

  test 'situação de cada checkout sem compra' do
    queued = checkout(at: 10.minutes.ago, phone: '+5511999999999')
    expired = checkout(at: 3.days.ago, phone: '+5511999999998')
    failed = checkout(phone: '+5511999999997', first_notified_at: 1.day.ago, skip_reason: 'API Oficial: bloqueado')
    delivered = checkout(phone: '+5511999999996', first_notified_at: 1.day.ago, whatsapp_status: 'delivered')
    no_phone = checkout

    stages = report.rows.to_h { |r| [r.checkout, r.stage] }

    assert_equal %w[queued expired failed delivered no_phone], [queued, expired, failed, delivered, no_phone].map { stages[_1] }
    assert_equal 1, report.summary[:failed]
    assert_equal 1, report.summary[:sent]
  end

  test 'filtros da lista e séries dos gráficos' do
    checkout(phone: '+5511999990000', customer_name: 'Ana Souza', total_price: 300,
             line_items: [{ title: 'Vestido', quantity: 2 }])
    checkout(at: 1.day.ago, email: 'joao@example.com', total_price: 50, line_items: [{ title: 'Vestido', quantity: 1 }])

    assert_equal ['Ana Souza'], report.filter(q: 'ana').map(&:name)
    assert_equal ['Ana Souza'], report.filter(q: '99990000').map(&:name)
    assert_equal ['joao@example.com'], report.filter(status: 'no_phone').map(&:name)
    assert_equal [300, 50], report.filter(sort: 'value').map { _1.checkout.total_price.to_i }
    assert_equal [['Vestido', { carts: 2, units: 3, recovered: 0 }]], report.top_products
    assert_equal 31, report.daily[:labels].size
    assert_equal 2, report.daily[:abandoned].sum
    assert_equal 24, report.by_hour.size
    assert_equal 2, report.funnel.first[1]
  end

  test 'cliques no link entram no resumo, no funil e no filtro' do
    clicked = checkout(phone: '+5511900000009', first_notified_at: 1.day.ago, link_clicks: 2)
    checkout(phone: '+5511900000008', first_notified_at: 1.day.ago)

    assert_equal 1, report.summary[:clicked]
    assert_equal 50.0, report.summary[:click_rate]
    assert_includes report.funnel, ['Clicou no link', 1]
    assert_equal [clicked], report.filter(clicked: '1').map(&:checkout)
  end
end
