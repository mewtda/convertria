require 'test_helper'

class Ses::DmarcCheckTest < ActiveSupport::TestCase
  def policy(domain, records)
    Ses::DmarcCheck.new(domain, lookup: ->(name) { records.fetch(name, []) }).policy
  end

  test 'reads the policy of the domain' do
    assert_equal 'reject', policy('loja.com.br', '_dmarc.loja.com.br' => ['v=DMARC1; p=reject;'])
  end

  test 'a subdomain inherits the record of the parent domain' do
    assert_equal 'none', policy('news.loja.com.br', '_dmarc.loja.com.br' => ['v=DMARC1;p=none'])
  end

  test 'other TXT records are not DMARC' do
    assert_equal :missing, policy('loja.com.br', '_dmarc.loja.com.br' => ['v=spf1 -all'])
  end

  test 'a DNS failure is unknown, not missing' do
    check = Ses::DmarcCheck.new('loja.com.br', lookup: ->(_name) { raise Resolv::ResolvTimeout })
    assert_equal :unknown, check.policy
  end
end
