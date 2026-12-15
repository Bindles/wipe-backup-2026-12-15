module ApplicationCable
  class Channel < ActionCable::Channel::Base
    # current_user is defined by the connection (identified_by), not by the channel.
    def current_user
      connection.current_user
    end
  end
end
