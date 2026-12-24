# An error of the database undoes everything done since the transaction began, also when the code rescues it, and then
# Rails takes the COMMIT for done: PostgreSQL answers it with ROLLBACK, or, when it was the connection that was lost,
# Rails opens another and commits nothing there. Whoever called believes it was saved. An email that couldn't be queued
# (Emails::Urgent.send_for rescues it, so that it never stops the charge) lost what a student owed this way, and the class
# was marked as settled (23 Dec 2026). Now such a commit raises, and Rails rolls back as after any error.
#
# Until that commit nothing more may be saved either. When the connection is lost just as a transaction inside another one
# (requires_new) ends, Rails throws it away, and what the rest of the outer one writes is saved at once, line by line, on a
# new connection. So the lost one is kept until the outer transaction ends: it refuses everything asked of it. One that still
# works, where only the inner one's end failed, is hung up (FrozenDatabase): else the outer COMMIT would save the inner one's half too.
module LostTransaction
  def commit_db_transaction
    return super if @raw_connection&.transaction_status == PG::PQTRANS_INTRANS

    raise ActiveRecord::TransactionRollbackError, "nothing was saved: an error of the database earlier in the transaction was rescued"
  end

  def throw_away!
    return super unless transaction_open?

    hang_up if @raw_connection
  end
end
ActiveSupport.on_load(:active_record_postgresqladapter) { prepend LostTransaction }
