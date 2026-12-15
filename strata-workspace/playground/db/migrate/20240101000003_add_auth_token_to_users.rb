class AddAuthTokenToUsers < ActiveRecord::Migration[7.1]
  def change
    # The single-page app authenticates the ActionCable socket with this token, because a
    # WebSocket handshake cannot read the cookie session. It is rotated on every login.
    add_column :users, :auth_token, :string
    add_index :users, :auth_token, unique: true
  end
end
