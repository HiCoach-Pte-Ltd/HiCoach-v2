require "test_helper"

class Coach::HomeSummaryTest < ActiveSupport::TestCase
  # Sat 12 Dec 2026, 8:45 am Singapore time: the sample world's "now".
  def now = t("2026-12-12 08:45")
  def coach = coach_profiles(:daniel)
  def summary(at: now, for_coach: coach) = Coach::HomeSummary.new(for_coach, now: at).call

  # Daniel's December at Sat 12 Dec 8:45 am, after HiCoach's fee (S$80 lesson -> S$76.12):
  # 20 taught lessons and James Wong's late cancellation = 21 x 7612.
  LESSON = 7_612

  test "earned so far is December's earnings after the fee, James Wong's late cancellation included" do
    assert_equal 21 * LESSON, summary.dig(:month, :earned_cents)
  end

  test "a waived late cancellation still counts: the coach keeps the money" do
    cancellations(:james_wong_late).update!(waived_at: now, waived_by: users(:daniel))
    assert_equal 21 * LESSON, summary.dig(:month, :earned_cents)
  end

  test "earned so far adds up earnings of every source, by the date earned" do
    CoachEarning.create!(coach_profile: coach, amount_cents: 5_000, source: "package_credit_used", earned_at: t("2026-12-10 12:00"))
    CoachEarning.create!(coach_profile: coach, amount_cents: 70_000, source: "package_upfront", earned_at: t("2026-12-11 12:00"))
    assert_equal 21 * LESSON + 75_000, summary.dig(:month, :earned_cents)
  end

  test "booked counts confirmed lessons later this month at price minus the fee" do
    # Marcus today, Priya and Alex on Sunday, Sarah Chen x2. Chloe's two and Ravi's three are paid
    # with credit that puts nothing more in the wallet.
    assert_equal 5 * LESSON, summary.dig(:month, :booked_cents)
  end

  test "booked leaves out requests, lessons waiting for the student and lessons next month" do
    assert_equal "waiting_for_coach", lessons(:james_wu_request).status
    lessons(:james_wu_request).update!(starts_at: t("2026-12-16 18:00"), ends_at: t("2026-12-16 19:00"))
    lessons(:priya_request).update!(starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"), status: "waiting_for_student")
    assert_equal "confirmed", lessons(:chloe_jan_2).status
    assert_equal 5 * LESSON, summary.dig(:month, :booked_cents)
  end

  test "a lesson that has ended but is still confirmed is not booked any more" do
    assert_equal 4 * LESSON, summary(at: t("2026-12-12 10:30")).dig(:month, :booked_cents)
  end

  test "a 90-minute booked lesson counts at its price minus the fee" do
    lessons(:marcus_today).update!(ends_at: t("2026-12-12 10:30"))
    assert_equal 4 * LESSON + 11_468, summary.dig(:month, :booked_cents)
  end

  test "a lesson or class that runs past midnight stays on Home until it ends" do
    lessons(:marcus_today).update!(starts_at: t("2026-12-15 23:30"), ends_at: t("2026-12-16 00:30"))
    shown = ->(at) { summary(at: t(at)).dig(:today, :lessons).map { _1[:id] } }
    marcus = lessons(:marcus_today).id
    assert_includes shown.("2026-12-15 23:45"), marcus
    assert_equal marcus, shown.("2026-12-16 00:10").first
    assert_not_includes shown.("2026-12-16 00:30"), marcus

    # Only what is still going: the evening's earlier lesson is yesterday's.
    earlier = lessons(:marcus_today).dup.tap { _1.update!(starts_at: t("2026-12-15 22:00"), ends_at: t("2026-12-15 23:00")) }
    assert_not_includes shown.("2026-12-16 00:10"), earlier.id

    lessons(:marcus_today).update!(status: "cancelled")
    CoachSport.find_or_create_by!(coach_profile: coach, sport: sports(:tennis)) { _1.hourly_rate_cents = 8000 }
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(starts_at: "2026-12-15T23:30:00+08:00", duration_minutes: 60,
      location_name: "Kallang", capacity: 4, min_students: 1, title: "Late rally", rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 - _1 * 500 } }), now: now).call
    classes = -> { summary(at: t("2026-12-16 00:10")).dig(:today, :group_classes).map { _1[:id] } }
    assert_empty classes.call, "nobody joined"
    GroupClasses::Join.new(group_class, users(:lisa), now: now, myself: true).call
    assert_equal [ group_class.id ], classes.call
  end

  test "a booked lesson with a distance charge counts with it, minus the fee" do
    lessons(:marcus_today).update!(surcharge_cents: 3000, surcharge_km: 5)
    # S$110, less 3.6% (S$3.96) and S$1.
    assert_equal 4 * LESSON + 10_504, summary.dig(:month, :booked_cents)
  end

  test "a booked lesson with one of HiCoach's codes counts what the full price brings, and with the coach's own code less" do
    lessons(:marcus_today).update!(promo_code: PromoCode.create!(code: "HALF50", percent_off: 50))
    assert_equal 5 * LESSON, summary.dig(:month, :booked_cents)
    lessons(:marcus_today).update!(promo_code: PromoCode.create!(code: "FREE100", percent_off: 100))
    assert_equal 5 * LESSON, summary.dig(:month, :booked_cents)

    lessons(:marcus_today).update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50))
    # S$40, less 3.6% (S$1.44) and S$1.
    assert_equal 4 * LESSON + 3_756, summary.dig(:month, :booked_cents)
  end

  test "a confirmed S$0 lesson later this month adds nothing to booked" do
    lessons(:marcus_today).update!(rate_cents: 0)
    assert_equal 4 * LESSON, summary.dig(:month, :booked_cents)
  end

  test "next lesson is the first confirmed lesson on a later Singapore day, as a lesson card" do
    assert_equal Coach::LessonCard.call(lessons(:priya_next_sunday), money: true), summary.dig(:today, :next_lesson)
    assert_equal "Priya Lim", summary.dig(:today, :next_lesson, :learner_name)
  end

  test "a lesson later today is not the next lesson" do
    lessons(:priya_next_sunday).update!(status: "cancelled")
    lessons(:alex_next_sunday).update!(status: "cancelled")
    assert_equal "2026-12-14T19:00:00+08:00", summary.dig(:today, :next_lesson, :starts_at)
    assert_includes summary.dig(:today, :lessons).map { _1[:learner_name] }, "Chloe"
  end

  test "next lesson counts a lesson waiting for the student" do
    lessons(:priya_next_sunday).update!(status: "waiting_for_student")
    assert_equal "waiting_for_student", summary.dig(:today, :next_lesson, :status)
  end

  test "next lesson skips lessons waiting for the coach, cancelled, declined and completed" do
    %i[priya_next_sunday alex_next_sunday].each { lessons(_1).update!(status: "declined") }
    lessons(:ravi_nair_dec_14).update!(status: "cancelled")
    lessons(:james_wu_request).update!(starts_at: t("2026-12-13 07:00"), ends_at: t("2026-12-13 08:00"))
    lessons(:sarah_chen_dec_17).update!(status: "completed")
    assert_equal lessons(:chloe_dec_19).id, summary.dig(:today, :next_lesson, :id)
  end

  test "next lesson is null when nothing is coming, and for a new coach" do
    Lesson.where(coach_profile: coach).where("starts_at >= ?", t("2026-12-13 00:00")).update_all(status: "cancelled")
    assert_nil summary.dig(:today, :next_lesson)
    assert summary[:today].key?(:next_lesson)
    assert_nil summary(for_coach: coach_profiles(:new_coach)).dig(:today, :next_lesson)
  end

  test "next lesson is sent even when today has no lessons" do
    s = summary(at: t("2026-12-09 12:00"))
    assert_equal [], s.dig(:today, :lessons)
    assert_equal "Marcus Tan", s.dig(:today, :next_lesson, :learner_name)
  end

  test "a lesson the coach cancelled earns nothing" do
    cancellations(:james_wong_late).update!(reason: "coach", cancelled_by: users(:daniel))
    CoachEarning.where(lesson: lessons(:james_wong_cancelled)).destroy_all
    assert_equal 20 * LESSON, summary.dig(:month, :earned_cents)
  end

  test "month boundary: at 00:30 on Fri 1 Jan 2027 Singapore time (still 31 Dec in UTC) the month is January" do
    CoachEarning.create!(coach_profile: coach, amount_cents: 4_000, source: "lesson_charge", earned_at: t("2027-01-01 00:10"))
    CoachEarning.create!(coach_profile: coach, amount_cents: 900, source: "lesson_charge", earned_at: t("2026-12-31 23:50"))
    s = summary(at: t("2027-01-01 00:30"))
    assert_equal "January", s.dig(:month, :name)
    assert_equal 4_000, s.dig(:month, :earned_cents)
    assert_equal 468_336, s.dig(:month, :best_month_cents), "November is still the best"
    CoachEarning.create!(coach_profile: coach, amount_cents: 400_000, source: "package_upfront", earned_at: t("2026-12-20 10:00"))
    assert_equal 21 * LESSON + 900 + 400_000, summary(at: t("2027-01-01 00:30")).dig(:month, :best_month_cents), "December counts as an earlier month"
  end

  test "an existing coach with nothing this month has 0 earned, not null" do
    assert_equal 0, summary(at: t("2027-02-04 00:30")).dig(:month, :earned_cents)
  end

  test "best month is the highest earlier month, by when the money was earned" do
    # November: S$1,600 package + 39 x 7612 + one 90-minute 11468
    assert_equal 160_000 + 39 * LESSON + 11_468, summary.dig(:month, :best_month_cents)
    assert_equal 3 * LESSON, summary(at: t("2026-11-01 00:30")).dig(:month, :best_month_cents), "only October is earlier"
  end

  test "best month is null when no earlier month has earnings" do
    assert_nil summary(at: t("2026-10-10 12:00")).dig(:month, :best_month_cents)
  end

  test "there is no weekly figure" do
    assert_not summary[:money].key?(:this_week_cents)
    assert_not summary[:month].key?(:so_far_cents)
    assert_equal %i[wallet_cents pending_cents can_withdraw failed_line withdraw_by paid_on], summary[:money].keys
    assert_equal %i[name earned_cents booked_cents best_month_cents best_since_moving old_app_line], summary[:month].keys
  end

  test "today lists the day's lessons in time order, Singapore day" do
    assert_equal [ "Marcus Tan", "Chloe" ], summary.dig(:today, :lessons).map { _1[:learner_name] }
    assert_equal "2026-12-12", summary.dig(:today, :date)
  end

  test "today leaves out cancelled lessons" do
    assert_not_includes summary.dig(:today, :lessons).map { _1[:learner_name] }, "James Wong"
  end

  test "a lesson late on Singapore's Saturday is still today although it is Saturday morning in UTC" do
    lessons(:marcus_today).update!(starts_at: t("2026-12-12 00:30"), ends_at: t("2026-12-12 01:30"))
    assert_equal "Marcus Tan", summary.dig(:today, :lessons).first[:learner_name]
  end

  test "withdraw by tonight 11:59 pm, paid the next day when today is Saturday" do
    assert_equal t("2026-12-12 23:59"), Time.zone.parse(summary.dig(:money, :withdraw_by))
    assert_equal "2026-12-13", summary.dig(:money, :paid_on)
    assert_equal "2026-12-12T23:59:00+08:00", summary.dig(:money, :withdraw_by)
  end

  test "on a Wednesday the withdrawal cutoff is the coming Saturday" do
    s = summary(at: t("2026-12-09 12:00"))
    assert_equal "2026-12-12T23:59:00+08:00", s.dig(:money, :withdraw_by)
    assert_equal "2026-12-13", s.dig(:money, :paid_on)
  end

  test "on a Sunday the cutoff is the Saturday six days away" do
    assert_equal "2026-12-19T23:59:00+08:00", summary(at: t("2026-12-13 09:00")).dig(:money, :withdraw_by)
  end

  test "the wallet is the Wallet tab's available amount, with its pending amount beside it" do
    wallet = Coach::Wallet.new(coach, now: now).call
    money = summary[:money]
    assert_equal [ wallet[:available_cents], wallet[:pending_cents] ], money.values_at(:wallet_cents, :pending_cents)
    assert_equal [ 139_956, 7_612 ], money.values_at(:wallet_cents, :pending_cents)
    assert money[:can_withdraw]
  end

  test "after withdrawing everything, Home has nothing to withdraw but still shows what is pending" do
    Coach::Withdraw.new(coach, now: now).call
    money = summary[:money]
    assert_equal [ 0, 7_612, false ], money.values_at(:wallet_cents, :pending_cents, :can_withdraw)
  end

  test "the month block for the sample Saturday" do
    assert_equal({ name: "December", earned_cents: 159_852, booked_cents: 38_060, best_month_cents: 468_336, best_since_moving: false, old_app_line: nil },
                 summary[:month])
  end

  test "for a coach moved from the old app the best month is the best since moving, and it says so" do
    V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-10-01 10:00"))
    assert_equal [ 468_336, true, nil ], summary[:month].values_at(:best_month_cents, :best_since_moving, :old_app_line)
  end

  test "in the month of the move, the month to date says the old app's earnings aren't in it" do
    import = V1Import.create!(v1_table: "coaches", v1_id: SecureRandom.uuid, v2_table: "coach_profiles", v2_id: coach.id, created_at: t("2026-12-05 10:00"))
    assert_equal "What you earned in the old app isn't counted here.", summary[:month][:old_app_line]
    assert_nil summary(at: t("2027-01-04 10:00"))[:month][:old_app_line]
    import.update_columns(created_at: t("2026-12-01 00:30"))
    assert_nil summary[:month][:old_app_line], "moved on the 1st, the whole month is in v2"
  end

  test "students is the \"Your students\" card, and null for a coach with nothing to show" do
    assert_equal Coach::HomeStudents.new(coach, now: now).call, summary[:students]
    assert_equal [ "Alex Tan", "Priya Lim", "Chloe", "James Wong", "Marcus Tan" ], summary.dig(:students, :top).map { _1[:name] }
    assert_nil summary(for_coach: coach_profiles(:new_coach))[:students]
  end

  test "requests waiting adds lesson requests, series requests and reschedule requests" do
    assert_equal 4, summary[:requests_waiting]
  end

  test "calendar_connected follows the coach's Google connection" do
    assert summary[:calendar_connected]
    users(:daniel).calendar_connections.destroy_all
    assert_not summary[:calendar_connected]
  end

  test "the coach block names the coach and has the photo" do
    assert_equal({ first_name: "Daniel", photo_url: "https://hicoach.app/assets/img/people/daniel-reyes.webp" }, summary[:coach])
  end

  test "a new coach has no money figures" do
    s = summary(for_coach: coach_profiles(:new_coach))
    assert_not s[:money].key?(:this_week_cents)
    assert_nil s.dig(:month, :earned_cents)
    assert_nil s.dig(:month, :best_month_cents)
    assert_equal 0, s.dig(:month, :booked_cents)
    assert_equal [ 0, 0, false ], s[:money].values_at(:wallet_cents, :pending_cents, :can_withdraw)
    assert_equal [], s.dig(:today, :lessons)
    assert_equal 0, s[:requests_waiting]
    assert_not s[:calendar_connected]
  end

  test "lesson cards carry the fields later screens need" do
    lessons(:marcus_today).update!(location_detail: "Court 2")
    marcus, chloe = summary.dig(:today, :lessons)
    assert_equal({ id: lessons(:marcus_today).id, starts_at: "2026-12-12T09:00:00+08:00", ends_at: "2026-12-12T10:00:00+08:00",
                   learner_name: "Marcus Tan", learner_age: nil, payer_name: nil, location_name: "Farrer Park Tennis Centre", place_line: "Farrer Park Tennis Centre · Court 2",
                   private_note: "Bring the ball machine", private_note_from: nil, status: "confirmed", late_cancellation: false, expired: false, new_student_title: nil, weather_stopped: false,
                   rain: nil, series: nil, reschedule: nil, credit: nil, card_missing: false,
                   money: { line: "You earn S$76.12", card_cents: 8000, coach_receives_cents: 7612 } }, marcus)
    assert_nil chloe[:money], "credit covers Chloe's lesson"
    assert_equal "Paid with 1 h of credit", chloe.dig(:credit, :line)
    assert_equal "Lisa Moh", chloe[:payer_name]
    # Chloe was born in 2017: the coach sees the age she reaches this year, and next year's from 1 Jan.
    assert_equal "9 this year", chloe[:learner_age]
    assert_equal "10 this year", Coach::LessonCard.call(lessons(:chloe_today), now: t("2027-01-01 00:30"))[:learner_age]
    learners(:chloe).update!(birth_year: nil)
    assert_nil Coach::LessonCard.call(lessons(:chloe_today).reload, now: now)[:learner_age]
    assert_equal "Unit #12-04, tell the guard it's the tennis coach", chloe[:private_note]
    assert_equal({ weekday: 6 }, chloe[:series])
  end
end
