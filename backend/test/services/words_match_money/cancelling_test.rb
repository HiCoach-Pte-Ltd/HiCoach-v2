require "test_helper"

# What a screen says before a lesson is cancelled, against what cancelling then does to the money and
# the credit: one table, for every way a lesson is cancelled and every way it is paid. Sarah Koh's
# lesson is Thu 17 Dec 2026, 10:00 am, S$80; the coach's window is 24 hours.
class CancellingWordsMatchMoneyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  START = "2026-12-17 10:00".freeze
  EXPIRED = Date.new(2026, 12, 14)

  # How the lesson is paid. credit: [minutes, last day]; promo: percent off.
  PAID = {
    "card" => {},
    "credit" => { credit: [ [ 60 ] ] },
    "part credit" => { credit: [ [ 30 ] ] },
    "promo code" => { promo: 50 },
    "a code for the whole price" => { promo: 100 },
    "distance charge with no trip" => { surcharge_cents: 1000, surcharge_when_no_trip: true, credit: [ [ 60 ] ] },
    "distance charge only with a trip" => { surcharge_cents: 1000, surcharge_when_no_trip: false },
    "the lowest card payment" => { rate_cents: 300, credit: [ [ 55 ] ] },
    "free" => { rate_cents: 0 },
    "expired credit" => { credit: [ [ 60, EXPIRED ] ] },
    "part expired credit" => { credit: [ [ 30, EXPIRED ], [ 30 ] ] }
  }.freeze

  def coach = coach_profiles(:daniel)
  def sarah = @sarah ||= User.find(users(:sarah_koh).id)
  def lesson = Lesson.find(@lesson.id)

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

  test "the coach cancels for the weather: the words say what is charged and what comes back" do
    act = ->(now) { coach_cancels("weather", now) }
    wrong = PAID.keys.filter_map { |paid| compare(paid, t("2026-12-17 09:00"), act) }
    assert_empty wrong, wrong.join("\n")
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

  # Nil when the words match; else the line to read.
  def compare(paid, now, act)
    result = nil
    ActiveRecord::Base.transaction(requires_new: true) do
      with_payments do
        book(**PAID[paid])
        said = travel_to(now) { instance_exec(now, &act) }
        settle(@lesson.ends_at)
        did = outcome([ @lesson ], now)
        result = "#{paid}, #{Copy.day_time(now)}: said #{promised(said)}, did #{did}: #{said}" unless promised(said) == did
      end
      raise ActiveRecord::Rollback
    end
    @sarah = nil
    result
  end

  def book(credit: [], promo: nil, **attributes)
    give_card(sarah)
    credit.each { |minutes, last_day| give_credit(sarah, minutes, **{ expires_on: last_day }.compact) }
    code = PromoCode.create!(code: "SAVE#{promo}", coach_profile: coach, percent_off: promo) if promo
    travel_to(t("2026-12-12 08:45")) do
      @lesson = create_confirmed(learner: :sarah_koh, starts_at: t(START), ends_at: t(START) + 1.hour, promo_code: code, **attributes)
      CardHoldsJob.perform_now
    end
  end

  # The jobs that take the money and let go of holds, until after the lesson would have ended.
  def settle(ends_at)
    travel_to(ends_at + 6.minutes) do
      CardChargesJob.perform_now
      CardHoldsJob.perform_now
    end
  end

  # What happened: the cents taken from the card, and the minutes of credit that can be booked with again.
  def outcome(lessons, now)
    payments = CardPayment.where(lesson_id: lessons.map(&:id))
    assert_empty payments.select(&:held?), "a hold is still on the card"
    given = CreditBatch.where(lesson_id: lessons.map(&:id)).sum(:minutes)
    { cents: payments.sum { _1.charged_cents.to_i }, minutes: lessons.sum { Credits.back_minutes(_1, on: now.in_time_zone.to_date) } + given }
  end

  # What the words promise, in the same two figures.
  def promised(said)
    { cents: said.scan(/(?:you pay|is charged) S\$([\d,.]+\d)/).sum { |(sum)| (sum.delete(",").to_r * 100).to_i },
      minutes: said.scan(/((?:\d+ h )?(?:\d+ min )?)of credit (?:goes back|comes back|back for|for this weather)|lesson back as ((?:\d+ h )?(?:\d+ min )?)of credit/)
                   .sum { |found| minutes(found.compact.first) } }
  end

  def minutes(text) = text[/(\d+) h/, 1].to_i * 60 + text[/(\d+) min/, 1].to_i
end
