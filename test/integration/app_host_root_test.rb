require 'test_helper'

class AppHostRootTest < ActionDispatch::IntegrationTest
  test 'app.convertria.com.br root goes to the panel' do
    host! 'app.convertria.com.br'
    get '/'
    assert_redirected_to 'http://app.convertria.com.br/crm'
  end

  test 'other hosts still render the public landing at the root' do
    host! 'www.example.com'
    get '/'
    assert_response :success
  end
end
