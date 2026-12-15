Rails.application.configure do
  config.eager_load = true
  config.consider_all_requests_local = false
  config.action_dispatch.show_exceptions = :rescuable

  config.session_store :cookie_store, key: "_playground_session"
  config.middleware.use ActionDispatch::Cookies
  config.middleware.use config.session_store, config.session_options

  # Rails needs a secret before it will sign the session cookie.
  config.secret_key_base = ENV["SECRET_KEY_BASE"] if ENV["SECRET_KEY_BASE"].present?

  config.action_cable.disable_request_forgery_protection = true
end
