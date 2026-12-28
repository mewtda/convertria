require_relative '../shipping_test_helper'
require 'rake'

class FreteImportTest < ActiveSupport::TestCase
  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?('frete:importar_correios')
    stub_address
    stub_shopify
  end

  def import(client, input)
    previous = [$stdin, ENV['CLIENTE']]
    $stdin = StringIO.new(input)
    ENV['CLIENTE'] = client.slug
    capture_io { Rake::Task['frete:importar_correios'].execute }
  ensure
    $stdin, ENV['CLIENTE'] = previous
  end

  test 'grava as credenciais, testa a cotação e não mostra os valores' do
    client = shipping_client
    client.create_shipping_setting!(origin_cep: '32433022')
    stub_correios
    out, = import(client, "Running...\nCORREIOS:#{{ user: 'loja123', access_code: 'segredissimo', postcard: '0070' }.to_json}\n")

    assert_equal %w[loja123 segredissimo 0070], client.shipping_setting.reload.then { |s| [s.correios_user, s.correios_access_code, s.correios_postcard] }
    assert_match 'PAC R$ 18,39', out
    assert_no_match(/loja123|segredissimo|0070/, out)
  end

  test 'credenciais incompletas não apagam nada' do
    setting = shipping_setting
    assert_raises(SystemExit) { import(setting.client, 'CORREIOS:{"user":"x"}') }
    assert_equal 'usuario', setting.reload.correios_user
  end
end
