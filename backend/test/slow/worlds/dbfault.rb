# DBF=300: in the jobs, one question to the database in 300 really fails (DBC=50: one COMMIT in 50): cancelled, a deadlock, or
# the connection is lost. PostgreSQL itself fails it, so an open transaction is aborted as it would be. Off from 21:30 to
# midnight, so the day's check comes after 2 hours in which every job ran well.
#
# SWALLOWED: an error rescued inside a transaction. PostgreSQL has aborted it, and answers its COMMIT with a rollback, without an
# error: everything written in it is gone while the code goes on as if it were saved.
require_relative "risk"
module DbFault
  # HOT=5: one in 5 at a place where the error would be swallowed inside a transaction (risk.rb), also in what people press.
  HOT = 1.0 / ENV.fetch("HOT", "5").to_f
  # Most questions are reads outside a transaction, which can lose nothing: inside one it is one in DBT (60).
  RATE, COMMIT, INSIDE = [ ENV["DBF"], ENV.fetch("DBC", "50"), ENV.fetch("DBT", "60") ].map { 1.0 / _1.to_f }
  RANDOM, LOCK = Random.new(SEED + 99), Mutex.new
  COUNT, PLACES = Hash.new(0), Hash.new(0)
  KINDS = { cancelled: [ "57014", 0.5 ], deadlock: [ "40P01", 0.25 ], lost: [ nil, 0.25 ] }.freeze
  LINES = %r{backend/(app/.*)}

  class << self
    attr_accessor :off

    def on? = Thread.current[:in_job] && calm?
    # Not in the day's last hours, and not at the end.
    def calm? = !off && Time.current.in_time_zone.then { _1.hour * 60 + _1.min } < 21 * 60 + 30

    # An error of this kind, or caused by one.
    def mine?(error)
      return false unless Thread.current[:db_hit]
      while error
        return true if error.is_a?(ActiveRecord::ActiveRecordError) || error.is_a?(PG::Error)
        error = error.cause
      end
      false
    end

    def place = caller.filter_map { _1[LINES, 1] }.reject { _1.start_with?("app/services/coach_lock") }.first(4).join(" < ")

    def fail!(raw, sql)
      x = RANDOM.rand
      kind = x < 0.5 ? :cancelled : (x < 0.75 ? :deadlock : :lost)
      inside = raw.transaction_status == PG::PQTRANS_INTRANS
      what = sql.match?(/\ACOMMIT/i) ? "commit" : (inside ? "in a transaction" : "outside one")
      COUNT[[ kind, what ]] += 1
      Thread.current[:db_hit] = true
      Thread.current[:db_place] = "#{kind}, #{what}: #{place}"
      return raw.exec("SELECT pg_terminate_backend(pg_backend_pid())") if kind == :lost
      raw.exec("DO $$ BEGIN RAISE EXCEPTION 'failed on purpose (sim db)' USING ERRCODE = '#{KINDS[kind].first}'; END $$")
    end

    def in_job
      was, Thread.current[:in_job] = Thread.current[:in_job], true
      Thread.current[:db_hit] = false unless was
      yield
    ensure
      Thread.current[:in_job] = was
    end
  end

  def perform_query(raw, sql, *a, **o)
    if sql.match?(/\ACOMMIT/i) && [ PG::PQTRANS_INERROR, PG::PQTRANS_IDLE ].include?(raw.transaction_status) # idle: the connection was lost and another opened
      LOCK.synchronize do
        k = "#{DbFault.place} || first failed: #{Thread.current[:db_place]}"
        puts "SILENT #{Time.current.in_time_zone.strftime('%F %H:%M')} #{k}" if (PLACES[k] += 1) == 1
      end
    elsif raw.transaction_status == PG::PQTRANS_INTRANS && !sql.match?(/\A(BEGIN|COMMIT|ROLLBACK|SET|SHOW|SAVEPOINT|RELEASE)/i) && (risk = Risk.at) && DbFault.calm? && LOCK.synchronize { RANDOM.rand < HOT }
      LOCK.synchronize { COUNT[[ :hot, risk ]] += 1; DbFault.fail!(raw, sql) }
    elsif DbFault.on? && raw.transaction_status != PG::PQTRANS_INERROR && !sql.match?(/\A(BEGIN|ROLLBACK|SET|SHOW)/i)
      hit = LOCK.synchronize { RANDOM.rand < (sql.match?(/\ACOMMIT/i) ? COMMIT : (raw.transaction_status == PG::PQTRANS_INTRANS ? INSIDE : RATE)) }
      LOCK.synchronize { DbFault.fail!(raw, sql) } if hit
    end
    super
  end
  private :perform_query
end
ActiveRecord::ConnectionAdapters::PostgreSQLAdapter.prepend(DbFault)
