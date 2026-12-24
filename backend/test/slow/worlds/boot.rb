# Loads the app on a database of its own, whose name must start with hicoach_sim: every table in it is emptied.
APP = ENV.fetch("APP", File.expand_path("../../..", __dir__))
ENV["RAILS_ENV"] = "test"
ENV["RAILS_MAX_THREADS"] ||= "8"
ENV["DATABASE_URL"] ||= "postgresql:///hicoach_sim"
ENV["AIRWALLEX_WEBHOOK_SECRET"] = "sim-webhook-secret"
SEED = Integer(ENV.fetch("SEED", "1"))
Dir.chdir(APP)
require "#{APP}/config/environment"
require "active_support/testing/time_helpers"
require "action_dispatch/testing/integration"
require "fugit"
require "nokogiri"
Rails.logger.level = :fatal
ActiveRecord::Base.logger = nil
raise "not a sim database" unless ActiveRecord::Base.connection.current_database.start_with?("hicoach_sim")
abort "This database is older than the app: load it again (README)." if ActiveRecord::Base.connection_pool.migration_context.needs_migration?
R = Random.new(SEED)
Srand = srand(SEED)

# Empty tables, and ids that are the same for the same seed.
def fresh_database
  c = ActiveRecord::Base.connection
  tables = c.tables - %w[schema_migrations ar_internal_metadata]
  c.execute("TRUNCATE #{tables.map { c.quote_table_name(_1) }.join(', ')} CASCADE")
  c.execute("DROP SEQUENCE IF EXISTS sim_seq CASCADE")
  c.execute("CREATE SEQUENCE sim_seq")
  c.execute("CREATE OR REPLACE FUNCTION sim_uuid() RETURNS uuid LANGUAGE sql VOLATILE AS $$ SELECT md5('#{SEED}-' || nextval('sim_seq')::text)::uuid $$")
  tables.each do |t|
    id = c.columns(t).find { _1.name == "id" }
    c.execute("ALTER TABLE #{c.quote_table_name(t)} ALTER id SET DEFAULT sim_uuid()") if id && id.sql_type == "uuid"
  end
end
