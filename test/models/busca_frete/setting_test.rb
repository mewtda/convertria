require_relative '../../busca_frete_test_helper'

class BuscaFrete::SettingTest < ActiveSupport::TestCase
  test 'normaliza CEP de origem' do
    setting = bf_client.setting
    setting.update!(origin_cep: '14.800-000')
    assert_equal '14800000', setting.origin_cep
  end

  test 'rejeita CEP incompleto e cor inválida' do
    setting = bf_client.setting
    setting.origin_cep = '1480'
    setting.drawer_primary_color = 'azul'
    assert_not setting.valid?
    assert setting.errors[:origin_cep].any?
    assert setting.errors[:drawer_primary_color].any?
  end
end
