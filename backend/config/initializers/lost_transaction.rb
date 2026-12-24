# An error of the database undoes everything done since the transaction began, also when the code rescues it, and then
# Rails takes the COMMIT for done: PostgreSQL answers it with ROLLBACK, or, when it was the connection that was lost,
# Rails opens another and commits nothing there. Whoever called believes it was saved. An email that couldn't be queued
# (Emails::Urgent.send_for rescues it, so that it never stops the charge) lost what a student owed this way, and the class
# was marked as settled (23 Dec 2026). Now such a commit raises, and Rails rolls back as after any error.
module LostTransaction
  def commit_db_transaction
    return super if transaction_alive?

    raise ActiveRecord::TransactionRollbackError, "nothing was saved: an error of the database earlier in the transaction was rescued"
  end

  # Whether PostgreSQL still has the transaction open, with no error in it.
  def transaction_alive? = @raw_connection&.transaction_status == PG::PQTRANS_INTRANS
end
ActiveSupport.on_load(:active_record_postgresqladapter) { prepend LostTransaction }
