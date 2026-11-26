require_relative "boot"

# The same railties as the host app (no Active Storage, Action Cable, Action Mailbox or Action Text).
require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_view/railtie"
require "sprockets/railtie"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)
require "kapa"

module Dummy
  class Application < Rails::Application
    # No config.load_defaults, as in the host app, so tests run with the same framework defaults as production.
    # Bump it here first, then in the host app.

    config.autoload_lib(ignore: %w[assets tasks])

    config.time_zone = "Hawaii"

    # Settings the host app needs for the engine models.
    config.active_record.belongs_to_required_by_default = false
    config.active_record.use_yaml_unsafe_load = true
    config.active_record.default_column_serializer = YAML
  end
end
