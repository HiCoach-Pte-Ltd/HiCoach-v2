require_relative "boot"

require "rails/all"

require_relative "../lib/middleware/api_cors"
require_relative "../lib/middleware/script_policy"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Hicoach
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks middleware])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    config.time_zone = "Asia/Singapore"

    # A question names its columns, not "all of them". While a release adds a column, the servers already running go
    # on; without this, each of their database connections failed one booking or charge (tried 23 Dec 2026).
    config.active_record.enumerate_columns_in_select_statements = true

    # The coach app in the browser calls the API from its own address (lib/middleware/api_cors.rb).
    config.middleware.insert_before 0, ApiCors
    # Pages, styles and the API's answers go out compressed: Cloud Run doesn't do it, and the booking page with its
    # styles was 153 KB on the wire in place of 29 (23 Dec 2026). Pictures and fonts are compressed already.
    config.middleware.insert_after ApiCors, Rack::Deflater,
                                   include: %w[text/html text/css text/javascript application/json image/svg+xml]
    # Which scripts a page may run, for now only reported (lib/middleware/script_policy.rb).
    config.middleware.insert_before ActionDispatch::ContentSecurityPolicy::Middleware, ScriptPolicy

    # Active Record encryption keys (CalendarConnection tokens) come from the environment
    # (Secret Manager in production), never from committed files. Generate with
    # `bin/rails db:encryption:init`. Test keys live in config/environments/test.rb.
    config.active_record.encryption.primary_key = ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"]
    config.active_record.encryption.deterministic_key = ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"]
    config.active_record.encryption.key_derivation_salt = ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"]

    # The live connection (app/channels) is opened with a ticket and never with the browser's
    # cookies, so there is no visitor's sign-in for another site to borrow, and the phone apps send
    # no Origin to check.
    config.action_cable.disable_request_forgery_protection = true

    # Photos, videos and files go to the private bucket by addresses HiCoach signs itself (MediaStore), so Rails'
    # own upload and file addresses, open to anyone, aren't there.
    config.active_storage.draw_routes = false

    # UUID primary keys for every table.
    config.generators { |g| g.orm :active_record, primary_key_type: :uuid }
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
