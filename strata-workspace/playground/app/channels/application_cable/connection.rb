module ApplicationCable
  class Connection < ActionCable::Connection::Base
    identified_by :current_user

    # The cookie session is not available on the WebSocket handshake, so the client passes its
    # per-user token as a query parameter: /cable?token=...
    def connect
      self.current_user = authenticate
    end

    private

    def authenticate
      token = request.params[:token].to_s
      token.empty? ? nil : User.find_by(auth_token: token)
    end
  end
end
