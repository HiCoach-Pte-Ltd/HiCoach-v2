require "test_helper"
require "support/words_match_money"

# What a screen says before a lesson is cancelled, against what cancelling then does to the money and
# the credit: one table, for every way a lesson is cancelled and every way it is paid. Sarah Koh's
# lesson is Thu 17 Dec 2026, 10:00 am, S$80; the coach's window is 24 hours.
class CancellingWordsMatchMoneyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include WordsMatchMoney

  # Each way: what the screen says, then doing it.
  WAYS = {
    "the student cancels" => lambda do |now|
      said = Student::CancelPage.new(lesson, scope: "this_lesson", now: now, user: sarah).intro_lines.first
      Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: now).call
      said
    end,
    "the student asked the coach" => ->(now) { coach_cancels("student_asked", now) },
    "the coach cancels" => ->(now) { coach_cancels("other", now) },
    "the coach's holiday" => lambda do |now|
      said = Coach::HolidayPreview.new(coach, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: now).call
      Holidays::Set.new(coach, starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: now).call
      said[:lessons].find { _1[:lesson][:id] == @lesson.id }[:outcome].first
    end,
    "the student's holiday" => lambda do |now|
      dates = { learners: [ learners(:sarah_koh) ], starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: now }
      said = Student::HolidayReview.new(StudentHolidays::Plan.new(sarah, **dates), sarah, now: now).lines.sole.detail
      StudentHolidays::Set.new(sarah, **dates).call
      said
    end,
    "a holiday the coach sets for the student" => lambda do |now|
      dates = { learners: [ learners(:sarah_koh) ], starts_on: Date.new(2026, 12, 17), ends_on: Date.new(2026, 12, 17), now: now, coach: coach }
      said = Coach::StudentHolidayReview.new(StudentHolidays::Plan.new(coach.user, **dates), now: now).lines.sole.detail
      StudentHolidays::Set.new(coach.user, **dates).call
      said
    end
  }.freeze

  WAYS.each do |way, act|
    test "#{way}: the words say what is charged and what comes back" do
      wrong = PAID.keys.product([ "2026-12-15 12:00", "2026-12-16 12:00" ]).filter_map { |paid, at| compare(paid, t(at), act) }
      assert_empty wrong, wrong.join("\n")
    end
  end

  test "once it is cancelled, the coach's lesson says the credit that can be booked with again" do
    now = t("2026-12-15 12:00")
    said = PAID.keys.to_h do |paid|
      line = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        with_payments do
          book(**PAID[paid])
          travel_to(now) { Lessons::CancelByStudent.new(sarah, lesson, scope: "this_lesson", now: now).call }
          settle(@lesson.ends_at)
          line = Coach::LessonDetails.new(coach, lesson, now: now).call[:payment][:line]
          assert_equal outcome([ @lesson ], now)[:minutes], refunded_minutes(line.to_s), "#{paid}: #{line}"
        end
        raise ActiveRecord::Rollback
      end
      @sarah = nil
      [ paid, line ]
    end
    assert_equal [ "1 credit refunded, 1 left", "Sarah's 1 h of credit has expired",
                   "0.5 credits refunded, 0.5 left, the other 30 min has expired",
                   "0.5 credits refunded, 0.5 left, nothing charged to the card" ],
                 said.values_at("credit", "expired credit", "part expired credit", "part credit")
  end

  test "the coach cancels for the weather: the words say what is charged and what comes back" do
    act = ->(now) { coach_cancels("weather", now) }
    wrong = PAID.keys.filter_map { |paid| compare(paid, t("2026-12-17 09:00"), act) }
    assert_empty wrong, wrong.join("\n")
  end

  # A lesson moved from the old app that starts within 24 hours of the move goes ahead with no card saved: what is
  # charged is then owed (Payments::CardGrace.paid_at_once).
  { "student_asked" => "this_lesson", "weather" => "this_lesson", "taught in part" => nil }.each do |reason, scope|
    test "a moved lesson with no card saved, #{reason}: the coach reads what is owed" do
      { "card" => [ 8000, 0 ], "part credit" => [ 4000, 30 ] }.each do |paid, (owed, minutes)|
        with_payments do
          CreditBatch.where(payer: sarah).delete_all
          book(**PAID[paid])
          CardPayment.where(lesson: @lesson).delete_all
          PaymentCard.where(user: sarah).update_all(status: "replaced")
          moved = t("2026-12-16 11:00")
          V1Import.create!(v1_table: "bookings", v1_id: SecureRandom.uuid, v2_table: "lessons", v2_id: @lesson.id, booked_for: @lesson.starts_at, created_at: moved)
          said = if scope then travel_to(moved + 22.hours) { coach_cancels(reason, Time.current) }
          else Coach::WeatherOptions.new(coach, lesson, now: @lesson.starts_at + 30.minutes).call.to_s
          end
          assert_includes said, "Sarah owes #{Copy.money(owed)} (no card saved)"
          assert_no_match(/waive some or all of it afterwards/, said)
          assert_no_match(/is charged/, said)
          settle(@lesson.ends_at) if scope
          travel_to(@lesson.ends_at + 6.minutes) { CardChargesJob.perform_now } unless scope
          assert_equal [ owed, minutes ], [ UnpaidCharge.owing.sole.amount_cents, CreditUse.where(lesson_id: @lesson.id, status: "used").sum(:minutes) ], paid
          UnpaidCharge.delete_all
          Lesson.where(id: @lesson.id).update_all(status: "declined")
        end
        @sarah = nil
      end
    end
  end

  # Chloe's Saturdays from 19 Dec, stopped on Fri 18 Dec at noon: that week is late and on the card, the credit of
  # 2 Jan has expired and the credit of 9 Jan has not. The week of 12 Dec was before.
  { "the student" => ->(now) { student_stops(now) }, "the coach, asked by the student" => ->(now) { coach_stops("student_asked", now) },
    "the coach" => ->(now) { coach_stops("other", now) } }.each do |who, act|
    test "#{who} stops a weekly lesson, one week late and one with expired credit: the words match" do
      with_payments do
        weeks = saturdays
        now = t("2026-12-18 12:00")
        travel_to(now) { CardHoldsJob.perform_now }
        @lesson = weeks.first
        said = travel_to(now) { instance_exec(now, &act) }
        settle(weeks.last.ends_at)
        assert_equal outcome(weeks, now), promised(said), said
      end
    end
  end

  private

  def coach_cancels(reason, now)
    said = Coach::CancellationPreview.new(coach, lesson, reason: reason, scope: "this_lesson", now: now).call[:outcome].first
    Lessons::CancelByCoach.new(coach, lesson, reason: reason, scope: "this_lesson", now: now).call
    said
  end

  def saturdays
    lisa = users(:lisa)
    give_card(lisa)
    late, second = lessons(:chloe_dec_19), lessons(:chloe_jan_2)
    third = second.dup.tap { _1.update!(starts_at: t("2027-01-09 11:00"), ends_at: t("2027-01-09 12:00"), series_usual_starts_at: t("2027-01-09 11:00")) }
    CreditUse.where(lesson_id: [ late, second, third ].map(&:id)).delete_all
    CreditBatch.where(payer: lisa).delete_all
    [ late, second, third ].each { _1.update_columns(reserved_credit_minutes: 0) }
    [ [ second, EXPIRED ], [ third, Date.new(2030, 1, 1) ] ].each do |week, last_day|
      give_credit(lisa, 60, expires_on: last_day)
      Credits::Settle.new(week, now: t("2026-12-12 08:45")).call
    end
    [ late, second, third ]
  end

  def student_stops(now)
    said = Student::CancelPage.new(lesson, scope: "all_later", now: now, user: users(:lisa)).lines.map(&:cost_line).join(" ")
    Lessons::CancelByStudent.new(users(:lisa), lesson, scope: "all_later", now: now).call
    said
  end

  def coach_stops(reason, now)
    said = Coach::CancellationPreview.new(coach, lesson, reason: reason, scope: "all_later", now: now).call[:outcome].second
    Lessons::CancelByCoach.new(coach, lesson, reason: reason, scope: "all_later", now: now).call
    said
  end
end
