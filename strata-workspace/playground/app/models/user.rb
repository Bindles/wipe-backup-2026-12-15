class User < ApplicationRecord
  has_secure_password

  has_many :runs, dependent: :destroy
  has_many :snippets, dependent: :destroy

  validates :email, presence: true, uniqueness: { case_sensitive: false },
                    format: { with: URI::MailTo::EMAIL_REGEXP, message: 'is not a valid email' }

  before_validation :ensure_auth_token

  # Shape the single-page app expects from /api/signup, /api/login and /api/me.
  # The token is what the ActionCable socket authenticates with.
  def payload
    { id: id, email: email, auth_token: auth_token }
  end

  private

  def ensure_auth_token
    self.auth_token = SecureRandom.hex(24) if auth_token.blank?
  end
end
