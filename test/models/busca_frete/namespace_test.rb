require_relative '../../busca_frete_test_helper'

class BuscaFrete::NamespaceTest < ActiveSupport::TestCase
  test 'prefixo das tabelas' do
    assert_equal 'busca_frete_', BuscaFrete.table_name_prefix
  end

  test 'link do WhatsApp com a loja na mensagem' do
    url = BuscaFrete.whatsapp_url('loja.myshopify.com')
    assert url.start_with?('https://wa.me/5516991997608?text=')
    assert_includes CGI.unescape(url), 'loja.myshopify.com'
  end

  test 'cache em memória nos testes' do
    BuscaFrete.cache.write('x', 1)
    assert_equal 1, BuscaFrete.cache.read('x')
  end
end
