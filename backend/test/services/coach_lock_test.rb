require "test_helper"

class CoachLockTest < ActiveSupport::TestCase
  # A second database session, separate from the one the test runs in.
  def with_other_session
    cfg = ActiveRecord::Base.connection_db_config.configuration_hash
    conn = PG.connect({ dbname: cfg[:database], host: cfg[:host], port: cfg[:port],
                        user: cfg[:username], password: cfg[:password] }.compact)
    yield conn
  ensure
    conn&.close
  end

  def other_session_can_lock?(coach)
    with_other_session do |conn|
      conn.exec("BEGIN")
      got = conn.exec_params("SELECT pg_try_advisory_xact_lock(#{CoachLock::KEY_SQL})", [ coach.id ]).getvalue(0, 0)
      conn.exec("ROLLBACK")
      got == "t" || got == true
    end
  end

  test "returns what the block returns" do
    assert_equal 42, CoachLock.with(coach_profiles(:daniel)) { 42 }
  end

  test "while the block runs, no other session can take the same coach's lock" do
    CoachLock.with(coach_profiles(:daniel)) do
      assert_not other_session_can_lock?(coach_profiles(:daniel))
      assert other_session_can_lock?(coach_profiles(:mei)), "another coach's writes are not held up"
    end
  end

  test "the block runs inside a transaction: an error undoes its writes" do
    lesson = lessons(:marcus_today)
    assert_raises(RuntimeError) do
      CoachLock.with(coach_profiles(:daniel)) do
        lesson.update!(status: "cancelled")
        raise "stop"
      end
    end
    assert_equal "confirmed", lesson.reload.status
  end
end
