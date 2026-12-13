require "test_helper"

# What each pushed notice says on the phone, the address it opens and whether it is an alarm.
class Push::WordsTest < ActiveSupport::TestCase
  Words = Push::Words

  def daniel = users(:daniel)
  def marcus = users(:marcus)
  def lisa = users(:lisa)
  def today = lessons(:marcus_today)

  def words(user, kind, lesson: nil, series: nil, data: {})
    Words.for(Notify.record(user: user, kind: kind, lesson: lesson, series: series, data: data))
  end

  def said(message) = [ message.title, message.body, message.address, message.alarm ]

  # Chloe's lesson on Sat 19 Dec at 9:00 am, paid for by her mother Lisa.
  def chloe_lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))

  test "the kinds that have no words yet are listed, and wait for piece 5" do
    not_yet = Notification::KINDS - Words::KINDS - Words::NEVER
    assert_equal %w[
      booking_accepted booking_declined time_taken request_expired series_accepted series_declined week_skipped
      reschedule_accepted reschedule_declined lesson_cancelled_by_coach coach_holiday
      cancellation_waived reschedule_withdrawn weather_reported weather_waived reschedule_lapsed
      coach_holiday_removed coach_holiday_changed link_confirmed link_taken link_declined class_joined class_taken
      class_left class_cancelled class_too_few class_late_charge class_place_taken class_weather_stopped class_wait_ended
      price_rise price_drop price_rise_cancelled rate_rise_for_new_bookings price_rise_kept
      lesson_cancelled_by_student series_cancelled_by_student
      lesson_charge_disputed lesson_dispute_returned payout_paid payout_failed distance_charge_changed
      package_bought package_renews_soon package_renewed package_renewal_stopped
      parent_joined parent_removed lesson_credit_given lesson_changed_by_parent student_holiday_set
      student_holiday_removed student_holiday_changed calendar_event_restored credit_extended lesson_changed_by_hicoach
      weather_report_accepted weather_report_declined
      no_show_withdrawn no_show_accepted no_show_declined
      lesson_disagreement_answered lesson_disagreement_files_added lesson_disagreement_decided
    ], not_yet
    assert_empty Words::KINDS - Notification::KINDS
    assert_equal %w[lesson_cancelled_account_off], Words::NEVER
    assert_nil words(daniel, "time_taken", lesson: today)
    assert_nil words(marcus, "lesson_cancelled_account_off", lesson: today)
  end

  test "a booking request says who asked for which time, and opens the coach's requests as an alarm" do
    several = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    several.booking_times.create!(starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    several.booking_times.create!(starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
    one = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))

    assert_equal [ "Booking request", "Marcus Tan asked for a lesson on Sat 19 Dec, 9:00 am.", "/schedule?show=requests", true ],
                 said(words(daniel, "booking_requested", lesson: one))
    assert_equal "Marcus Tan asked for a lesson at one of 2 times, the first on Sat 19 Dec, 9:00 am.",
                 words(daniel, "booking_requested", lesson: several).body
    assert_equal "Marcus Tan asked for a lesson on Sat 19 Dec, 9:00 am instead of the skipped Sat 12 Dec lesson.",
                 words(daniel, "booking_requested", lesson: one, data: { skipped_date: "2026-12-12" }).body
  end

  test "a weekly request says the day, the time and the first week" do
    message = words(daniel, "series_requested", series: recurring_series(:sarah_koh_wednesdays),
                                                data: { starts_at: "2026-12-16T19:00:00+08:00", ends_at: "2026-12-16T20:00:00+08:00" })

    assert_equal [ "Series request", "Sarah Koh asked for weekly lessons, Wednesdays at 7:00 pm, from Wed 16 Dec.", "/schedule?show=requests", true ],
                 said(message)
  end

  test "a request to move a lesson says who asked and the new time; the coach's to the student is ordinary and opens the lesson" do
    lesson = chloe_lesson
    RescheduleRequest.create!(lesson: lesson, requested_by: lisa, scope: "this_lesson", status: "waiting",
                              new_starts_at: t("2026-12-20 10:00"), new_ends_at: t("2026-12-20 11:00"))

    asked = words(daniel, "reschedule_requested", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00", ends_at: "2026-12-20T11:00:00+08:00" })
    assert_equal [ "Reschedule request", "Lisa asked to move the lesson on Sat 19 Dec, 9:00 am to Sun 20 Dec, 10:00 am.", "/schedule?show=requests", true ],
                 said(asked)

    proposed = words(lisa, "reschedule_proposed", lesson: lesson,
                                                  data: { starts_at: "2026-12-20T10:00:00+08:00", ends_at: "2026-12-20T11:00:00+08:00", scope: "all_later" })
    assert_equal [ "Daniel asked to move a lesson",
                   "Daniel asked to move Chloe's lesson on Sat 19 Dec, 9:00 am to Sun 20 Dec, 10:00 am, and every later lesson with it.",
                   "/my/lessons/#{lesson.id}", false ], said(proposed)
    several = words(lisa, "reschedule_proposed", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00", times: [ {}, {}, {} ] })
    assert_equal "Daniel asked to move Chloe's lesson on Sat 19 Dec, 9:00 am to one of 3 new times.", several.body
  end

  test "a student's weather report says what they asked and until when the coach can answer" do
    assert_nil words(daniel, "student_weather_reported", lesson: today), "no report, nothing to push"

    report = StudentWeatherReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 08:30"), status: "waiting")
    assert_equal [ "Weather report", "Marcus asks you to cancel the lesson on Sat 12 Dec, 9:00 am for the weather. " \
                                     "Answer by 11:00 am. If you don't, it is accepted.", "/schedule?show=requests", true ],
                 said(words(daniel, "student_weather_reported", lesson: today))

    report.update!(stopped_at: t("2026-12-12 09:20"))
    assert_equal "Marcus reported that weather stopped play at 9:20 am in the lesson on Sat 12 Dec. Answer by 11:00 am. If you don't, it is accepted.",
                 words(daniel, "student_weather_reported", lesson: today).body
  end

  test "a no-show report says when the coach can answer until" do
    NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 09:15"), status: "waiting")
    message = words(daniel, "no_show_reported", lesson: today)

    assert_equal [ "No-show report", "/schedule?show=requests", true ], [ message.title, message.address, message.alarm ]
    assert_equal "Marcus reported that you didn't show up for the lesson on Sat 12 Dec, 9:00 am. Answer by midnight. " \
                 "If you don't, the lesson is cancelled and you aren't paid.", message.body
  end

  test "a hold lost close to the lesson: the coach's alarm asks for an answer, the student gets the urgent email's words" do
    data = { amount_cents: 8000, coach_name: "Daniel Reyes", learner_name: "Marcus Tan" }

    assert_equal [ "Payment not held", "Marcus's card can't be held for the lesson on Sat 12 Dec, 9:00 am any more. " \
                                       "Answer by Sat 12 Dec, 9:00 am. If you don't, the lesson stays on.", "/schedule?show=requests", true ],
                 said(words(daniel, "lesson_hold_lost", lesson: today, data: data))
    assert_equal [ "Fix the payment for your lesson on Sat 12 Dec",
                   "We can't hold S$80 on your card any more for your lesson with Daniel on Sat 12 Dec, 9:00 am. " \
                   "Fix it now. Until it's held, Daniel can call the lesson off.", WebAddress.url("account/pay/#{today.id}"), false ],
                 said(words(marcus, "lesson_hold_lost", lesson: today, data: data))
  end

  test "a hold that failed: the student gets the urgent email's words, the coach that the lesson is cancelled" do
    data = { card_failed: true, series_ended: false }

    assert_equal [ "Your lesson on Sat 12 Dec is cancelled",
                   "Your card failed, so your lesson with Daniel on Sat 12 Dec, 9:00 am is cancelled. Nothing was charged. " \
                   "You can book it again with a new card.", WebAddress.url("account/card"), false ],
                 said(words(marcus, "lesson_hold_failed", lesson: today, data: data))
    assert_equal [ "Lesson cancelled", "Marcus's payment couldn't be held, so the lesson with Marcus Tan on Sat 12 Dec, 9:00 am is cancelled. " \
                                       "Nothing was charged.", "/lessons/#{today.id}", false ],
                 said(words(daniel, "lesson_hold_failed", lesson: today, data: data))
  end

  test "a disagreement tells the other side, as an ordinary notice" do
    lesson = chloe_lesson

    assert_equal [ "Disagreement", "Lisa disagrees about the lesson on Sat 19 Dec, 9:00 am. Send your side, then HiCoach decides.",
                   "/schedule?show=requests", false ], said(words(daniel, "lesson_disagreed", lesson: lesson, data: { by: "Lisa Moh" }))
    assert_equal [ "Disagreement", "Daniel disagrees about Chloe's lesson on Sat 19 Dec, 9:00 am. Send your side.",
                   "/my/lessons/#{lesson.id}/disagreement", false ], said(words(lisa, "lesson_disagreed", lesson: lesson, data: { by: "Daniel Reyes" }))
  end

  test "each push names its Android channel: what waits on this person's answer in Requests and alarms, the rest in Other" do
    lesson = chloe_lesson
    NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 09:15"), status: "waiting")
    channel = ->(user, kind, on = today, data = {}) { words(user, kind, lesson: on, data: data).channel }
    hold = { amount_cents: 8000, coach_name: "Daniel Reyes", learner_name: "Marcus Tan" }

    # The coach's alarms.
    assert_equal "requests", channel.(daniel, "booking_requested", create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"),
                                                                                                 ends_at: t("2026-12-19 10:00")))
    assert_equal "requests", channel.(daniel, "no_show_reported")
    assert_equal "requests", channel.(daniel, "lesson_hold_lost", today, hold)
    # Not alarms, but each asks for an answer.
    assert_equal "requests", channel.(daniel, "lesson_disagreed", lesson, { by: "Lisa Moh" })
    assert_equal "requests", channel.(lisa, "lesson_disagreed", lesson, { by: "Daniel Reyes" })
    assert_equal "requests", channel.(lisa, "reschedule_proposed", lesson, { starts_at: "2026-12-20T10:00:00+08:00" })
    # A student's urgent kinds: a lesson is lost without them.
    assert_equal "requests", channel.(marcus, "lesson_hold_lost", today, hold)
    assert_equal "requests", channel.(marcus, "lesson_hold_failed", today, { card_failed: true })
    # A coach told of a lost payment, and the rain notice, only tell.
    assert_equal "other", channel.(daniel, "lesson_hold_failed", today, { card_failed: true })
    assert_equal "other", channel.(daniel, "rain_before_lesson", today, { starts_at: today.starts_at.iso8601 })
    assert_equal %w[requests reminders messages other], Words::CHANNELS
  end

  test "the rain notice says the rain card's words and opens the lesson" do
    message = words(daniel, "rain_before_lesson", lesson: today, data: { starts_at: today.starts_at.iso8601 })

    assert_equal [ "Rain near Farrer Park Tennis Centre in the last hour", "Before your 9:00 am lesson with Marcus Tan.",
                   "/lessons/#{today.id}", false ], said(message)
  end
end
