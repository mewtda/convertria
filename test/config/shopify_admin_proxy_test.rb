require 'test_helper'

class ShopifyAdminProxyTest < ActiveSupport::TestCase
  PROXY_ENV = %w[SHOPIFY_PROXY_URL FIXIE_URL QUOTAGUARDSTATIC_URL].freeze

  setup { @saved = PROXY_ENV.index_with { |k| ENV.delete(k) } }
  teardown { PROXY_ENV.each { |k| @saved[k] ? ENV[k] = @saved[k] : ENV.delete(k) } }

  test 'sem variável, a loja é chamada direto' do
    http = Net::HTTP.new('loja.myshopify.com', 443)
    assert_nil http.proxy_address
  end

  test 'com o proxy configurado, a loja sai pelo IP fixo com usuário e senha' do
    ENV['FIXIE_URL'] = 'http://fixie:s%40nha@proxy.example.com:80'
    http = Net::HTTP.new('loja.myshopify.com', 443)
    assert_equal 'proxy.example.com', http.proxy_address
    assert_equal 80, http.proxy_port
    assert_equal 'fixie', http.proxy_user
    assert_equal 's@nha', http.proxy_pass
  end

  test 'SHOPIFY_PROXY_URL tem prioridade sobre o add-on' do
    ENV['FIXIE_URL'] = 'http://a:b@fixie.example.com:80'
    ENV['SHOPIFY_PROXY_URL'] = 'http://c:d@outro.example.com:9293'
    assert_equal 'outro.example.com', Net::HTTP.new('loja.myshopify.com', 443).proxy_address
  end

  test 'outros destinos não passam pelo proxy' do
    ENV['FIXIE_URL'] = 'http://a:b@proxy.example.com:80'
    assert_nil Net::HTTP.new('graph.facebook.com', 443).proxy_address
    assert_nil Net::HTTP.new('myshopify.com.evil.example', 443).proxy_address
  end

  test 'HTTParty (usado pela gem shopify_api) também sai pelo proxy' do
    ENV['FIXIE_URL'] = 'http://a:b@proxy.example.com:80'
    connection = HTTParty::ConnectionAdapter.call(URI('https://loja.myshopify.com/admin/api/2025-10/shop.json'), {})
    assert_equal 'proxy.example.com', connection.proxy_address
  end
end
