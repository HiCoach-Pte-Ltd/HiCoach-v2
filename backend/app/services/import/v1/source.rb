module Import
  module V1
    # The restored copy of v1's database: a second connection that can only read. The session is set
    # read-only (default_transaction_read_only), so Postgres itself refuses a write, and nothing here
    # switches that off. It is opened only when the import runs and is not in config/database.yml, so
    # no db: task ever touches it.
    class Source < ActiveRecord::Base
      self.abstract_class = true

      class NotReadOnly < StandardError; end

      # config: { url: "postgres://..." }, or the pieces of a connection.
      def self.connect!(config)
        establish_connection(config.merge(variables: { default_transaction_read_only: "on" }))
        check_read_only!
      end

      # The rows a query finds, as hashes. Every read of v1 goes through here.
      # shortcut: a whole result is held in memory, fine for tables of thousands of rows; read in
      # batches if the live counts (findings, query 8.1) show a table in the millions.
      def self.rows(sql)
        check_read_only!
        connection.select_all(sql).to_a
      end

      # A table's columns and their types, { "id" => "uuid", ... }; empty when v1 has no such table.
      def self.columns(table)
        rows("SELECT attname AS name, format_type(atttypid, NULL) AS type FROM pg_attribute " \
             "WHERE attrelid = to_regclass(#{connection.quote(table)}) AND attnum > 0 AND NOT attisdropped").to_h { [ _1["name"], _1["type"] ] }
      end

      # When v1 last wrote a booking or a message, as far as this copy knows: an older copy than expected shows here.
      def self.newest
        rows("SELECT greatest((SELECT max(updated_at) FROM bookings), (SELECT max(created_at) FROM messages)) AS at").first["at"]
          &.in_time_zone
      end

      # Until connect! has run, Rails would hand this class v2's own connection, which can write.
      def self.check_read_only!
        return if connection.select_value("SHOW transaction_read_only") == "on"

        raise NotReadOnly, "The connection to v1's database is not read-only, so the import won't use it."
      end
      private_class_method :check_read_only!
    end
  end
end
