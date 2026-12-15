class ApplicationController < ActionController::Base
  # Disable CSRF for API endpoints. Session-based auth via cookie is our auth model.
  skip_before_action :verify_authenticity_token

  helper_method :current_user

  private

  def current_user
    return @current_user if defined?(@current_user)
    uid = session[:user_id]
    @current_user = uid ? User.find_by(id: uid) : nil
  end

  def require_login
    unless current_user
      render json: { error: 'login required' }, status: 401
    end
  end
end
