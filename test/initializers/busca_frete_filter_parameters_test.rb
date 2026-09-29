require_relative '../busca_frete_test_helper'

class BuscaFrete::FilterParametersTest < ActiveSupport::TestCase
  test 'segredos dos provedores não vão para o log' do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter('credentials' => { 'access_code' => 'segredo', 'user' => 'u' }, 'access_code' => 'segredo')
    assert_equal '[FILTERED]', filtered['access_code']
    assert_not_includes filtered.to_s, 'segredo'
  end
end
