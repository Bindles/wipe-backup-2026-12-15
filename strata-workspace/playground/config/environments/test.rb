Rails.application.configure do
  config.eager_load = false
  config.consider_all_requests_local = true
  config.server_timing = true

  config.action_controller.perform_caching = false
  config.cache_store = :null_store

  config.action_dispatch.show_exceptions = :none
  config.action_controller.allow_forgery_protection = false

  config.active_support.deprecation = :stderr
  config.active_support.disallowed_deprecation = :raise
  config.active_support.disallowed_deprecation_warnings = []

  # In-memory REPL registry and subprocesses are per-process, so tests run against the async
  # adapter rather than Redis.
  config.action_cable.cable = { 'adapter' => 'async' }

  config.active_job.queue_adapter = :test
end
