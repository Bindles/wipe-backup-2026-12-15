class SessionsController < ApplicationController
  def signup
    user = User.new(user_params)
    user.email = user.email.to_s.downcase

    if user.save
      session[:user_id] = user.id
      render json: { user: user.payload }
    else
      render json: { error: user.errors.full_messages.first }, status: 422
    end
  end

  def login
    user = User.find_by(email: params[:email].to_s.downcase)
    if user&.authenticate(user_params[:password])
      # Rotate on login: a token stolen from a browser profile stops working once the user
      # signs in again.
      user.update_column(:auth_token, SecureRandom.hex(24))
      session[:user_id] = user.id
      render json: { user: user.payload }
    else
      render json: { error: 'invalid email or password' }, status: 401
    end
  end

  def logout
    session.delete(:user_id)
    head :no_content
  end

  def me
    if current_user
      render json: { user: current_user.payload }
    else
      render json: { error: 'not signed in' }, status: 401
    end
  end

  private

  # The client posts flat JSON (no {user: {...}} wrapper), so permit at the top level.
  def user_params
    params.permit(:email, :password)
  end
end
