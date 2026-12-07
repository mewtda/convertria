require 'test_helper'

# A tela de login do Convertria precisa sair com a prévia do link (título, descrição e imagem),
# porque o WhatsApp e afins leem só o HTML.
class ShareMetaTest < ActionDispatch::IntegrationTest
  test 'login page has the Convertria link preview' do
    host! 'app.convertria.com.br'
    get '/crm/user/sign_in'
    assert_response :success
    assert_select 'meta[property="og:title"][content="Convertria · CRM by Mewtda"]'
    assert_select 'meta[property="og:image"]' do |tags|
      assert_match %r{\Ahttps?://app\.convertria\.com\.br/assets/og/convertria-.*\.jpg\z}, tags.first['content']
    end
    assert_select 'meta[name="twitter:card"][content="summary_large_image"]'
    assert_select 'link[rel="icon"][href="/favicon.svg"]'
    assert_select 'link[rel="apple-touch-icon"][href="/apple-touch-icon.png"]'
  end
end
