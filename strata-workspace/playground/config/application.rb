require_relative "boot"

require "rails"
# Only the parts of Rails this app actually uses — controllers, models, ActionCable.
require "action_controller/railtie"
require "action_view/railtie"
require "active_record/railtie"
require "active_model/railtie"
require "action_cable/engine"

Bundler.require(*Rails.groups)

module Playground
  class Application < Rails::Application
    config.load_defaults 7.1

    # JSON API + a static front end served out of public/. We deliberately do NOT use
    # config.api_only, because the session middleware the cookie auth needs is dropped
    # in api_only mode.
    config.eager_load = ENV["CI"].present?

    if ENV["PLAYGROUND_HOST"].present?
      config.hosts << ENV["PLAYGROUND_HOST"]
    end

    origins = (ENV["PLAYGROUND_ALLOWED_ORIGINS"] || "http://localhost:3000,http://127.0.0.1:3000")
    config.action_cable.allowed_request_origins = origins.split(",")
    config.action_cable.url = ENV["PLAYGROUND_CABLE_URL"] if ENV["PLAYGROUND_CABLE_URL"]

    config.paths["db"].migrate = ["db/migrate"]
    config.active_record.sqlite3_production_warning = false
  end
end
