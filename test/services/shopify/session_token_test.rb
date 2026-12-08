require 'test_helper'

class Shopify::SessionTokenTest < ActiveSupport::TestCase
  setup do
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "loja-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo')
  end

  def token(secret: 'segredo', aud: @client.shopify_api_key, dest: "https://#{@client.shopify_shop_url}", exp: 1.minute.from_now)
    JWT.encode({ iss: "#{dest}/admin", dest:, aud:, sub: '1', exp: exp.to_i, nbf: 1.minute.ago.to_i }, secret, 'HS256')
  end

  test 'a token signed with the client secret for its own shop is accepted' do
    client, payload = Shopify::SessionToken.verify!(token)

    assert_equal @client, client
    assert_equal '1', payload['sub']
  end

  test 'wrong secret, other shop, unknown app or expired token are refused' do
    [token(secret: 'outro'), token(dest: 'https://outra.myshopify.com'), token(aud: 'nada'), token(exp: 1.hour.ago), ''].each do |bad|
      assert_raises(Shopify::SessionToken::Invalid) { Shopify::SessionToken.verify!(bad) }
    end
  end
end
