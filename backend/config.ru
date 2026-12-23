# This file is used by Rack-based servers to start the application.

ENV["WEB_SERVER"] = "1" # it waits for the database only so long (config/database.yml)
require_relative "config/environment"
ServerSettings.check! if Rails.env.production?

run Rails.application
Rails.application.load_server
