class IntegrationController < ActionController::API
  before_action :authenticate_integration!

  attr_reader :current_integration

  private

  def authenticate_integration!
    token = request.headers['Authorization'].to_s.split(' ').last
    integration = token.present? && IntegrationUser.find_by(api_secret: token, active: true)

    unless integration
      render json: { error: 'Unauthorized' }, status: :unauthorized
      return
    end

    @current_integration = integration
  end
end
