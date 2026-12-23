# A frozen database keeps its connections and never answers. Its own statement_timeout never comes either, so a page
# waited without end (tried 23 Dec 2026: over 40 seconds). With answer_timeout set (config/database.yml: web servers
# only), this hangs up after that long, and Rails and the app go on as they do when a connection is lost.
# TCP's own limits are no help: Cloud Run reaches the database through a file, not over a network.
module FrozenDatabase
  # A connection that was idle is asked for a sign of life before it is used, which takes no time at all.
  SIGN_OF_LIFE = 5

  # Rails takes a lost connection for a "no" here, and opens another.
  def active? = hang_up_after(SIGN_OF_LIFE) { super }

  private

  def perform_query(...) = hang_up_after(@config[:answer_timeout]) { super }

  def hang_up_after(seconds)
    return yield unless @config[:answer_timeout]

    # The line's end tells Rails that the question was sent, so it may have been carried out.
    Timeout.timeout(seconds, PG::ConnectionBad, "the database didn't answer in #{seconds} seconds\n") { yield }
  rescue PG::ConnectionBad, ActiveRecord::ConnectionFailed # the second when it was preparing the question
    hang_up
    raise
  end

  def hang_up
    @raw_connection.socket_io.shutdown
    # PG only notices once it has read to the end, and then this raises.
    loop { @raw_connection.consume_input }
  rescue PG::Error, SystemCallError, IOError
    nil
  end

  # Before a ROLLBACK, Rails asks the database to stop what it is doing, over a new connection that has no limit.
  def cancel_any_running_query
    super unless @raw_connection&.status == PG::CONNECTION_BAD
  end
end
ActiveSupport.on_load(:active_record_postgresqladapter) { prepend FrozenDatabase }
