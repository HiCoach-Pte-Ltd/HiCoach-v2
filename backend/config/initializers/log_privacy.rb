# What errors would otherwise quote into the server's log. What a request sent is filtered in
# filter_parameter_logging.rb.

# PostgreSQL ends an error with a DETAIL line that holds the values: "Failing row contains (...)" is a person's email,
# number and scrambled password. Terse leaves it out and keeps the sentence, which names the table and the column.
module TerseDatabaseErrors
  private

  def configure_connection
    @raw_connection.set_error_verbosity(PG::PQERRORS_TERSE)
    super
  end
end
ActiveSupport.on_load(:active_record_postgresqladapter) { prepend TerseDatabaseErrors }
