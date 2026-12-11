require "pg"

# The made-up v1 database the import's tests read. No copy of the real v1 exists here: this one has
# v1's table shapes (test/support/v1/schema.sql) and made-up rows (the other files in that folder),
# among them the odd rows the import must cope with.
#
# It lives in the test database, in a Postgres schema of its own called "v1", so every parallel test
# worker has one. It is built once per test process over a connection of its own, and tests never
# change it: like the real copy, the import can only read it.
module V1Database
  ROWS = Hash.new { |rows, table| rows[table] = [] }

  # The id of a made-up v1 row, the same on every run: V1Database.id(:lisa).
  def self.id(name) = Digest::UUID.uuid_v5(Digest::UUID::OID_NAMESPACE, "v1-#{name}")

  # What the files in test/support/v1 call to put rows in a v1 table.
  def self.add(table, rows) = ROWS[table].concat(rows)

  def self.build!
    return if @built == base[:database]

    plain = PG.connect(dbname: base[:database], host: base[:host], port: base[:port], user: base[:username], password: base[:password])
    plain.type_map_for_queries = PG::BasicTypeMapForQueries.new(plain)
    plain.exec("SET client_min_messages TO warning; DROP SCHEMA IF EXISTS v1 CASCADE; CREATE SCHEMA v1; SET search_path TO v1")
    plain.exec(File.read(File.join(__dir__, "v1/schema.sql")))
    ROWS.each do |table, rows|
      rows.each do |row|
        places = (1..row.size).map { "$#{_1}" }.join(", ")
        plain.exec_params("INSERT INTO #{table} (#{row.keys.join(', ')}) VALUES (#{places})", row.values)
      end
    end
    @built = base[:database]
  ensure
    plain&.close
  end

  # How the import's connection reaches it.
  def self.config = base.merge(schema_search_path: "v1")

  # The same, as the address the v1:import task is given.
  def self.url
    "postgres:///#{base[:database]}?#{base.slice(:host, :port, :username, :password).compact.merge(schema_search_path: 'v1').to_query}"
  end

  def self.base = ActiveRecord::Base.connection_db_config.configuration_hash

  # For a test class: the import's connection is open on the made-up v1 during each test and closed
  # after it, so no other test finds it open.
  module Connected
    def before_setup
      super
      V1Database.build!
      Import::V1::Source.connect!(V1Database.config)
    end

    def after_teardown
      super
      Import::V1::Source.remove_connection
    end

    # The v2 login a made-up v1 person was written as, or nil when they were left out.
    def moved(name)
      User.find_by(id: V1Import.find_by!(v1_table: "users", v1_id: V1Database.id(name)).v2_id)
    end

    def left_out(name) = V1Import.find_by!(v1_table: "users", v1_id: V1Database.id(name)).skip_reason
  end
end

Dir[File.join(__dir__, "v1/*.rb")].sort.each { require _1 }
