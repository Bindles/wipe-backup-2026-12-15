Rails.application.configure do
  config.enable_reloading = true
  config.eager_load = false
  config.consider_all_requests_local = true
  config.server_timing = true

  # Cookie session store: this is what keeps the playground signed in.
  config.session_store :cookie_store, key: "_playground_session"
  config.middleware.use ActionDispatch::Cookies
  config.middleware.use config.session_store, config.session_options

  config.action_dispatch.show_exceptions = :none
  config.action_controller.allow_forgery_protection = false
  config.static_cache_control = "public, max-age=300"

  config.action_cable.disable_request_forgery_protection = true
end
