ENV['BUSCA_FRETE_API_KEY'] ||= 'test-api-key'
ENV['BUSCA_FRETE_API_SECRET'] ||= 'test-api-secret'

require 'test_helper'
require 'webmock/minitest'

WebMock.disable_net_connect!(allow_localhost: true)

module BuscaFreteTestHelper
  PROVIDER_CREDENTIALS = {
    'frenet' => { 'token' => 'frenet-token' },
    'melhor_envio' => { 'token' => 'me-token' },
    'mandae' => { 'token' => 'mandae-token' },
    'correios' => { 'user' => 'usuario', 'access_code' => 'codigo', 'postcard' => '0079000000' }
  }.freeze

  def bf_client(**attrs)
    BuscaFrete::Client.create!({
      shop_domain: "loja-#{SecureRandom.hex(4)}.myshopify.com", access_token: 'shpat_test',
      status: 'active', plan_key: 'basico', quota_limit: 5000,
      cycle_started_at: 10.days.ago, cycle_ends_at: 20.days.from_now
    }.merge(attrs))
  end

  def bf_credential(client, provider, **attrs)
    client.provider_credentials.create!({
      provider: provider, enabled: true, environment: 'production',
      credentials: PROVIDER_CREDENTIALS.fetch(provider)
    }.merge(attrs))
  end

  def sample_package
    BuscaFrete::PackageBuilder::Package.new(weight_kg: BigDecimal('0.5'), length_cm: 20, width_cm: 15,
                                            height_cm: 10, value: BigDecimal('150'))
  end

  def signed_proxy_query(shop, extra = {})
    params = { 'shop' => shop, 'path_prefix' => '/apps/busca-frete', 'timestamp' => Time.now.to_i.to_s }.merge(extra)
    message = params.sort.map { |k, v| "#{k}=#{v}" }.join
    params.merge('signature' => OpenSSL::HMAC.hexdigest('SHA256', BuscaFrete.api_secret, message))
  end

  def session_token_for(shop, **overrides)
    now = Time.now.to_i
    JWT.encode({
      iss: "https://#{shop}/admin", dest: "https://#{shop}", aud: BuscaFrete.api_key, sub: '1',
      exp: now + 60, nbf: now - 5, iat: now, jti: SecureRandom.uuid, sid: SecureRandom.hex(8)
    }.merge(overrides), BuscaFrete.api_secret, 'HS256')
  end
end

class ActiveSupport::TestCase
  include BuscaFreteTestHelper

  setup { BuscaFrete.cache.clear }
end
