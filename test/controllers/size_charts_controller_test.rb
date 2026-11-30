require 'test_helper'

class SizeChartsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com")
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
  end

  test 'importa as tabelas padrão e mostra o código de instalação' do
    post import_size_charts_path
    assert_redirected_to size_charts_path
    assert_equal 3, @client.size_charts.count

    get size_charts_path
    assert_response :success
    assert_includes response.body, 'Vestidos, blusas e conjuntos'
    assert_includes response.body, @client.reload.size_chart_setting.public_token
  end

  test 'cria e edita uma tabela pelo editor de linhas' do
    post size_charts_path, params: {
      size_chart: { name: 'Calças', gender: 'feminino', measures: %w[cintura quadril], product_types: 'Calça, Saia', active: '1' },
      rows: [{ size: '36', cintura: '66-70', quadril: '92-96' }, { size: '38', cintura: '70 - 74', quadril: '96-100' }, { size: '' }]
    }
    chart = @client.size_charts.sole
    assert_equal %w[36 38], chart.sizes
    assert_equal [70.0, 74.0], chart.range_for('38', 'cintura')
    assert_equal %w[Calça Saia], chart.product_types

    patch size_chart_path(chart), params: { size_chart: { name: 'Calças', measures: %w[cintura quadril] },
                                            rows: [{ size: '36', cintura: '0', quadril: '92' }] }
    assert_response :unprocessable_entity

    patch size_chart_settings_path, params: { size_chart_setting: { active: '1', link_text: 'Qual meu tamanho?', accent_color: '#222222' } }
    assert @client.size_chart_setting.reload.active?
  end
end
