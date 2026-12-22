require "test_helper"

# When a withdrawal can be sent (spec, "Payouts and earnings"): asked for by Saturday 11:59 pm Singapore
# time, it is paid that Sunday, not before; asked for from midnight, the Sunday after. Daniel has S$1,399.56.
class PayoutsSundayListTest < ActiveSupport::TestCase
  def due(at) = Payouts::List.new(now: t(at)).ready.map(&:withdrawal)
  def asked(at) = Coach::Withdraw.new(coach_profiles(:daniel), now: t(at)).call

  test "asked for at Saturday 11:59 pm: not on the list that night, on it from Sunday 12:00 am" do
    withdrawal = asked("2026-12-12 23:59")
    assert_equal [ [], 0 ], [ due("2026-12-12 23:59"), Payouts::List.due_count(t("2026-12-12 23:59")) ]
    assert_equal [ [ withdrawal ], 1 ], [ due("2026-12-13 00:00"), Payouts::List.due_count(t("2026-12-13 00:00")) ]
  end

  test "asked for at Sunday 12:00 am: not on that Sunday's list, on the next one's" do
    withdrawal = asked("2026-12-13 00:00")
    assert_empty due("2026-12-13 23:59")
    assert_equal [ withdrawal ], due("2026-12-20 00:00")
  end
end
