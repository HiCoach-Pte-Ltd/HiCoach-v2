require "test_helper"

# What each pushed notice says on the phone, the address it opens and whether it is an alarm.
class Push::WordsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  Words = Push::Words

  def daniel = users(:daniel)
  def marcus = users(:marcus)
  def lisa = users(:lisa)
  def coach = coach_profiles(:daniel)
  def today = lessons(:marcus_today)
  def saturdays = recurring_series(:chloe_saturdays)
  def wednesdays = recurring_series(:sarah_koh_wednesdays)
  def now = t("2026-12-12 08:45")

  def words(user, kind, lesson: nil, series: nil, holiday: nil, data: {})
    Words.for(Notify.record(user: user, kind: kind, lesson: lesson, series: series, holiday: holiday, data: data))
  end

  def said(message) = [ message.title, message.body, message.address, message.alarm ]

  # Chloe's lesson on Sat 19 Dec at 9:00 am, paid for by her mother Lisa.
  def chloe_lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))

  # Daniel's Beginners' clinic on Wed 16 Dec at 8:00 am, with Marcus in it.
  def clinic
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    give_card(marcus)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
               capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 }, { students: 4, hourly_rate_cents: 5500 } ] }
    group_class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    GroupClasses::Join.new(group_class, marcus, now: now, myself: true).call
    group_class
  end

  test "another time for a skipped week that came to nothing is picked for that week again, not booked as a new lesson" do
    travel_to now
    week = Series::SkipWeek.call(recurring_series(:chloe_saturdays), usual_starts_at: t("2026-12-19 11:00"), reason: "coach", by: daniel, now: now)
    asked = lessons(:chloe_jan_2)
    asked.update!(status: "declined", recurring_series: nil, series_usual_starts_at: nil,
                  make_up_series: week.recurring_series, make_up_usual_starts_at: week.usual_starts_at)
    data = { starts_at: "2027-01-02T11:00:00+08:00" }
    %w[booking_declined time_taken request_expired].each do |kind|
      message = words(lisa, kind, lesson: asked, data: data)
      assert_equal "/my/weeks/#{week.id}", message.address, kind
      assert_match(/Pick (another|a new) time for the skipped week\.\z/, message.body)
    end
    travel_to t("2027-01-17 11:00")   # 4 weeks after it, it can't be made up any more
    assert_match(/booking page\.\z/, words(lisa, "booking_declined", lesson: asked, data: data).body)
  end

  test "a change to the account opens the screen that shows it, on the side it was recorded for" do
    travel_to now
    number = [ [ daniel, true ], [ lisa, false ] ].map { |user, coach| words(user, "whatsapp_number_changed", data: { to_coach: coach }) }
    assert_equal %w[/settings/whatsapp-number /my/account/whatsapp-number], number.map(&:address)
    assert_equal "Coaches now reach you at the new one. Open this to check the number, or to change it.", number.last.body

    first = words(daniel, "google_calendar_connected", data: { to_coach: true, another: false })
    another = words(lisa, "google_calendar_connected", data: { to_coach: false, another: true })
    assert_equal [ "Google Calendar is connected", "/settings/calendar" ], [ first.title, first.address ]
    assert_equal "Your lessons go into it now, and busy times there block bookings. Open this to see which Google account it is, or to disconnect it.", first.body
    assert_equal [ "Another Google Calendar is connected", "/my/account/calendar" ], [ another.title, another.address ]
  end

  test "a phone shows no bank digits and no reason for cancelling; the list of notices keeps both" do
    travel_to now
    give_phone(daniel)
    give_phone(lisa)
    lesson = chloe_lesson
    with_push do |fake|
      perform_enqueued_jobs(only: PushJob) do
        Notify.record(user: daniel, kind: "payout_paid", data: { amount_cents: 7612, bank_account: "DBS / POSB account ending 4321" })
        Lessons::CancelByCoach.new(coach, lesson, reason: "other", note: "Sick. Flu again", scope: "this_lesson", now: now).call
        Lessons::CancelByCoach.new(coach, lessons(:chloe_dec_19), reason: "other", note: "Moving away", scope: "all_later", now: now).call
      end
      bodies = fake.sent.map { |_, message| message.body }
      assert_includes bodies, "S$76.12 was paid to your bank account."
      assert_includes bodies, "Daniel cancelled Chloe's lesson on Sat 19 Dec, 9:00 am. Nothing is charged."
      assert(bodies.any? { _1.match?(/Nothing is charged\..* The \d* ?later lessons? (is|are) cancelled too\. .*The weekly lessons have stopped\./) }, bodies.inspect)
      assert_no_match(/4321|reason|Sick|Flu|Moving/, bodies.join(" "))
    end
    assert_equal "S$76.12 was paid to your DBS / POSB account ending 4321.", Words.for(Notification.find_by!(kind: "payout_paid")).body
    assert_match(/Daniel's reason: Sick\. Flu again\z/, Words.for(Notification.find_by!(kind: "lesson_cancelled_by_coach", lesson: lesson)).body)
  end

  test "a phone doesn't say which card can't be charged any more; the notice does" do
    travel_to now
    notice = Notify.record(user: lisa, kind: "card_stopped",
                           data: { card: "Visa ending 4242", bookings: [ { lesson_id: chloe_lesson.id, by: "2026-12-18T09:00:00+08:00" } ] })
    assert_match(/\AHiCoach can't charge your card any more \(Visa ending 4242\)\. Add a new one/, Words.for(notice).body)
    assert_match(/\AHiCoach can't charge your card any more\. Add a new one/, Words.for_phone(notice).body)
  end

  test "a class called off: a phone shows no reason, and nothing after one that has changed since" do
    travel_to now
    group_class = clinic
    GroupClasses::Cancel.new(coach, group_class, scope: "this_class", reason: "other", note: "Court closed", now: now).call
    notice = Notification.find_by!(user: marcus, kind: "class_cancelled")
    assert_includes Words.for(notice).body, "Daniel's reason: \"Court closed\"."
    assert_match(/8:00 am\. Nobody is charged\. Ask Daniel/, Words.for_phone(notice).body)
    notice.update_columns(body: notice.body.sub("Daniel's", "Dr Priya's"))
    assert_match(/8:00 am\. Nobody is charged\. Ask Daniel/, Words.for_phone(Notification.find(notice.id)).body)
    group_class.reload.update_columns(cancelled_note: "Rain")
    assert_match(/8:00 am\.\z/, Words.for_phone(Notification.find(notice.id)).body)
  end

  test "a package paid for with nothing left to pay says no amount" do
    travel_to now
    data = { coach_name: "Daniel Reyes", hours: 10, sport_name: "Tennis", price_cents: 0, minutes_left: 600 }
    assert_equal "You bought 10 hours of tennis with Daniel. 10 h of credit is left to book with Daniel.", words(lisa, "package_bought_by_you", data: data).body
  end

  test "every kind has words, on each side it is recorded for, and every kind but lesson_cancelled_account_off is pushed" do
    travel_to now
    assert_equal Notification::KINDS - Words::NEVER, Words::KINDS
    assert_equal %w[lesson_cancelled_account_off], Words::NEVER
    assert_nil words(marcus, "lesson_cancelled_account_off", lesson: today)
    assert_empty (Words::COACH_ONLY + Words::BOTH_SIDES) - Notification::KINDS

    # A made-up record each kind can be about: Chloe's lesson with every report on it, her weekly
    # lessons with a skipped week, Daniel's holiday and a class place.
    lesson = chloe_lesson
    group_class = clinic
    place = group_class.places.sole
    group_class.update!(weather_stopped_at: t("2026-12-16 08:20"), weather_played_minutes: 30)
    WeatherReport.create!(lesson: lesson, reported_by: daniel, reported_at: now, stopped_at: t("2026-12-19 09:20"), step_minutes: 15,
                          played_minutes: 30, unplayed_minutes: 30)
    StudentWeatherReport.create!(lesson: lesson, reported_by: lisa, reported_at: now, status: "waiting")
    NoShowReport.create!(lesson: lesson, reported_by: lisa, reported_at: now, status: "waiting")
    Disagreement.create!(lesson: lesson, opened_by: lisa, side: "student", opened_at: now, reason: "Short", decided_at: now, outcome: "refunded",
                         refunded_minutes: 60, refunded_cents: 8000)
    CardPayment.create!(lesson: lesson, payer: lisa, payment_card: give_card(lisa), amount_cents: 8000, charged_cents: 8000, status: "charged", intent_id: "int_refunded")
               .card_refunds.create!(amount_cents: 8000, status: "failed", failure_reason: "refused")
    weekly = GroupClassSeries.create!(coach_profile: coach, sport: sports(:tennis), weekday: 3, start_minute: 480, duration_minutes: 60,
                                      starts_on: Date.new(2026, 12, 16), location_name: "Kallang Tennis Centre", capacity: 4, min_students: 1,
                                      rates: group_class.rates, title: "Beginners' clinic", cancellation_window_hours: 24, weather_step_minutes: 30,
                                      monthly_price_cents: 18_000)
    group_class.update!(group_class_series: weekly)
    month = ClassMonth.create!(group_class_series: weekly, learner: learners(:chloe), payer: lisa, month: Date.new(2027, 1, 1),
                               joining: false, value_cents: 18_000, amount_cents: 18_000, status: "unpaid")
    holiday = coach_holidays(:daniel_christmas)
    LessonLink.create!(coach_profile: coach, lesson: lesson, place_chosen_by: "coach")
    at = ->(text) { t(text).iso8601 }
    data = {
      starts_at: at.("2026-12-19 09:00"), ends_at: at.("2026-12-19 10:00"), lesson_starts_at: at.("2026-12-19 09:00"),
      new_starts_at: at.("2026-12-20 10:00"), was_starts_at: at.("2026-12-19 08:00"), was_ends_at: at.("2026-12-19 09:00"),
      location_name: "Kallang Tennis Centre", was_location_name: "Farrer Park Tennis Centre", stopped_at: at.("2026-12-19 09:20"),
      answer_by: at.("2026-12-19 11:00"), approve_by: at.("2026-12-18 09:00"), add_by: at.("2026-12-18 09:00"), pay_by: at.("2026-12-18 09:00"), free_until: at.("2026-12-15 08:00"),
      link_url: "https://hicoach.app/p/daniel-reyes",
      learner_name: "Chloe", learner_names: [ "Chloe" ], payer_name: "Lisa Moh", parent_name: "Tom Moh", coach_name: "Daniel Reyes",
      student_name: "Chloe", by: "Lisa Moh", set_by_name: "Lisa Moh", changed_by_name: "Lisa Moh", change: "cancelled",
      line: "Put back in your Google Calendar.", record_type: "Lesson", record_id: lesson.id,
      date: "2026-12-26", usual_date: "2026-12-26", skipped_date: "2026-12-12",
      group_class_id: group_class.id, place_id: place.id, title: "Beginners' clinic", joined: 1, capacity: 4, min_students: 2,
      amount_cents: 8000, price_cents: 76_000, minutes: 30, hours: 10, sport_name: "Tennis", sport_id: sports(:tennis).id,
      minutes_left: 120, expires_on: "2027-03-31", previous_expires_on: "2027-01-31", bank_account: "DBS account ending 1234", pays_from: "2026-12-20",
      rate_cents: 9000, previous_rate_cents: 8000, new_booking_rate_cents: 9000, previous_new_booking_rate_cents: 8000,
      starts_on: "2026-12-24", ends_on: "2026-12-27", was_starts_on: "2026-12-21", was_ends_on: "2026-12-27", reason: "coach",
      lessons: [ { lesson_id: lesson.id, starts_at: at.("2026-12-19 09:00"), charged: false } ],
      author_name: "Lisa Moh", stars: 5, sent_on: "2026-12-09"
    }
    # Kinds that read a key in a shape of their own.
    only = { "child_lesson_changed" => { children: [ { name: "Chloe", coach: "Daniel Reyes", times: [ at.("2026-12-19 09:00") ] } ] },
             "credit_ends_soon" => { today: "2027-03-17", coach_slug: "daniel-reyes" },
             "distance_charge_changed" => { lessons: 1, old_cents: 0, new_cents: 1000 }, "lesson_place_changed" => { lessons: 1 }, "class_place_missed" => { reason: "declined" },
             "class_terms_changed" => { lines: [ "From Wed 13 Jan the class is at Bishan." ] },
             "card_stopped" => { card: "Visa ending 4242", bookings: [ { lesson_id: lesson.id, by: at.("2026-12-18 09:00") } ] },
             "lesson_price_lowered" => { old_cents: 8000, new_cents: 6000, card_cents: 6000 },
             "payout_released" => { standing: "To be paid on Sun 20 Dec" },
             "owed_marked_paid" => { paid_to: "coach", noun: "lesson" },
             "class_month_unpaid" => { class_month_id: month.id, month: "2027-01-01" }, "class_month_lost" => { class_month_id: month.id, month: "2027-01-01" } }
    rules = { rule: "4% + S$1", package_rule: "4% + S$0.50 + S$0.50 an hour", now_rule: "3.6% + S$1", now_package_rule: "3.6% + S$0.50 + S$0.50 an hour" }
    only.merge!("fee_change" => rules, "fee_change_cancelled" => rules)

    # Every kind, the one never pushed too, has words for the list of notices (piece 12).
    Notification::KINDS.each do |kind|
      Words.sides(kind).each do |side|
        user = side == :coach ? daniel : lisa
        series = saturdays if kind.start_with?("price_", "series_", "week_")
        notification = Notify.record(user: user, kind: kind, lesson: lesson, series: series, holiday: holiday,
                                     data: data.merge(only.fetch(kind, {})).merge(to_coach: side == :coach))
        assert_equal side.to_s, notification.side, "#{kind} recorded on the wrong side"
        message = Words.new(notification).message
        assert message, "#{kind} has no words for the #{side}"
        assert message.title.present? && message.body.present?, "#{kind}, #{side}: #{message.inspect}"
        assert_match %r{\A(/|https://)}, message.address, "#{kind}, #{side}"
        assert_includes Words::CHANNELS, message.channel
      end
    end

    # The same for a student and another parent without a name: "New student" reads "the student", and no title, sentence
    # or email line opens with it in small letters.
    [ learners(:chloe), place.learner ].each { _1.update!(name: "New student") }
    unnamed = ->(hash) { JSON.parse(hash.to_json.gsub(/Tom Moh|(?<=")Chloe(?=")/, "New student")) }
    more = { "class_place_lost" => { "keeps_other_weeks" => true } }
    opened = Notification::KINDS.flat_map do |kind|
      Words.sides(kind).flat_map do |side|
        series = saturdays if kind.start_with?("price_", "series_", "week_")
        notification = Notify.record(user: side == :coach ? daniel : lisa, kind: kind, lesson: lesson, series: series, holiday: holiday,
                                     data: unnamed.(data.merge(only.fetch(kind, {}))).merge(more.fetch(kind, {}), "to_coach" => side == :coach))
        message = Words.new(notification).message
        email = Emails::Urgent.message(notification) if Words::URGENT.include?(kind) && side == :student
        [ message.title, message.body, email&.subject, *email&.lines ].compact
      end
    end
    assert_includes opened, "The student changed the student's lesson"
    assert_includes opened, "The student keeps the other weeks."
    assert_empty opened.grep(/(\A|[.?!:] )the student\b/)
  end

  test "a push is useful until its request runs out or the payment to approve or the rain is over, and any other for a day" do
    travel_to now
    asked = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    lesson = chloe_lesson
    until_of = ->(*args, **with) { words(*args, **with).expires_at }
    a_day = now + 24.hours

    assert_equal asked.answer_by, until_of.(daniel, "booking_requested", lesson: asked)
    assert_equal wednesdays.answer_by, until_of.(daniel, "series_requested", series: wednesdays, data: { starts_at: "2026-12-16T19:00:00+08:00" })

    assert_equal a_day, until_of.(daniel, "reschedule_requested", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00" }), "no request waits"
    move = RescheduleRequest.create!(lesson: lesson, requested_by: lisa, scope: "this_lesson", new_starts_at: t("2026-12-20 10:00"), new_ends_at: t("2026-12-20 11:00"))
    assert_equal move.answer_by, until_of.(daniel, "reschedule_requested", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00" })

    weather = StudentWeatherReport.create!(lesson: lesson, reported_by: lisa, reported_at: now, status: "waiting")
    assert_equal weather.answer_by, until_of.(daniel, "student_weather_reported", lesson: lesson)
    absent = NoShowReport.create!(lesson: lesson, reported_by: lisa, reported_at: now, status: "waiting")
    assert_equal absent.answer_by, until_of.(daniel, "no_show_reported", lesson: lesson)
    assert_equal lesson.starts_at, until_of.(daniel, "lesson_hold_lost", lesson: lesson)

    assert_equal t("2026-12-14 18:00"), until_of.(lisa, "lesson_needs_approval", lesson: lesson, data: { approve_by: "2026-12-14T18:00:00+08:00", amount_cents: 8000 })
    assert_equal t("2026-12-12 09:00"), until_of.(marcus, "rain_before_lesson", lesson: today, data: { starts_at: "2026-12-12T09:00:00+08:00" })

    assert_equal a_day, until_of.(marcus, "booking_declined", lesson: today)
  end

  test "a push sent late never tells of a time that has gone: a booked or moved lesson that has started, a time to add a card by" do
    travel_to now
    lesson = chloe_lesson
    until_of = ->(*args, **with) { words(*args, **with).expires_at }

    %w[booking_accepted reschedule_accepted].each do |kind|
      at = ->(its) { { starts_at: its.starts_at.iso8601 } }
      assert_equal t("2026-12-12 09:00"), until_of.(marcus, kind, lesson: today, data: at.(today)), "#{kind}: it starts in 15 minutes"
      assert_equal now + 24.hours, until_of.(lisa, kind, lesson: lesson, data: at.(lesson)), "#{kind}: it starts next week"
    end
    booked = { change: "booked", children: [ { name: "Chloe", coach: "Daniel Reyes", times: [ today.starts_at.iso8601 ] } ] }
    assert_equal t("2026-12-12 09:00"), until_of.(lisa, "child_lesson_changed", lesson: today, data: booked)
    assert_equal t("2026-12-12 18:00"), until_of.(lisa, "lesson_card_missing", lesson: lesson, data: { add_by: "2026-12-12T18:00:00+08:00" })
    assert_equal now + 24.hours, until_of.(lisa, "lesson_card_missing", lesson: lesson, data: { add_by: "2026-12-18T09:00:00+08:00" })
    assert_equal now + 24.hours, until_of.(lisa, "lesson_card_missing", lesson: lesson, data: { pay_now: true, amount_cents: 8000 })

    notice = Notify.record(user: marcus, kind: "booking_accepted", lesson: today)
    phone = give_phone(marcus)
    Push.deliver(notice, phone, now: t("2026-12-12 09:05"))
    assert_equal "expired", PushMessage.find_by!(notification: notice).outcome
  end

  test "bookings, weekly lessons and lesson links: the family hears the coach's answer, the coach what a student did with a link" do
    travel_to now
    lesson = chloe_lesson
    asked = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    sarah = users(:sarah_koh)
    # The booking page suggests times near the one asked for (Student::BookingPage.wanted_query).
    book = ->(day) { "/my/coaches/daniel-reyes/book?length=60&wanted=2026-12-#{day}%3A00%3A00%2B08%3A00" }

    assert_equal [ "Chloe's lesson is booked", "Daniel accepted Chloe's lesson on Sat 19 Dec, 9:00 am.", "/my/lessons/#{lesson.id}", false ],
                 said(words(lisa, "booking_accepted", lesson: lesson))
    assert_equal [ "Your lesson is booked", "Daniel accepted your lesson on Sat 12 Dec, 9:00 am.", "/my/lessons/#{today.id}", false ],
                 said(words(marcus, "booking_accepted", lesson: today))
    assert_equal [ "Lesson on Sat 19 Dec not booked", "Daniel couldn't take your lesson on Sat 19 Dec, 9:00 am. Nothing is charged. Pick another time on Daniel's booking page.", book.("19T09"), false ],
                 said(words(marcus, "booking_declined", lesson: asked))
    assert_equal [ "This time has been taken", "Sun 20 Dec, 10:00 am with Daniel was taken first, so Chloe's lesson stays on Sat 19 Dec, 9:00 am.",
                   "/my/lessons/#{lesson.id}", false ], said(words(lisa, "time_taken", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00" }))
    assert_equal [ "This time has been taken", "Wed 16 Dec, 7:00 pm with Daniel was taken before it was confirmed. Nothing is charged. " \
                                               "Pick a new time on Daniel's booking page.", book.("16T19"), false ],
                 said(words(sarah, "time_taken", series: wednesdays, data: { starts_at: "2026-12-16T19:00:00+08:00" }))
    assert_equal [ "Lesson on Sat 19 Dec not booked", "Daniel didn't answer in time, so your lesson on Sat 19 Dec, 9:00 am isn't booked. Nothing is charged. " \
                                        "Pick another time on Daniel's booking page.", book.("19T09"), false ],
                 said(words(marcus, "request_expired", lesson: asked, data: { starts_at: "2026-12-19T09:00:00+08:00" }))
    assert_equal [ "Weekly lessons not booked", "Daniel didn't answer in time, so your weekly lessons from Wed 16 Dec aren't booked. " \
                                                "Nothing is charged. Pick another time on Daniel's booking page.", book.("16T19"), false ],
                 said(words(sarah, "request_expired", series: wednesdays, data: { starts_at: "2026-12-16T19:00:00+08:00" }))
    assert_equal [ "Chloe's weekly lesson is booked", "Daniel accepted Chloe's weekly lesson, Saturdays at 11:00 am, from Sat 12 Dec. Skipped: Sat 26 Dec.",
                   "/my/lessons/#{lessons(:chloe_today).id}", false ],
                 said(words(lisa, "series_accepted", series: saturdays, data: { starts_at: "2026-12-12T11:00:00+08:00", skipped_dates: [ "2026-12-26" ] }))
    assert_equal [ "Weekly lessons not booked", "Daniel couldn't take your weekly lessons, Wednesdays at 7:00 pm. Nothing is charged. Pick another time on Daniel's booking page.",
                   book.("16T19"), false ], said(words(sarah, "series_declined", series: wednesdays, data: { starts_at: "2026-12-16T19:00:00+08:00" }))
    assert_equal [ "No lesson for Chloe on Sat 26 Dec", "Daniel is away. Pick another time by Sat 23 Jan.", "/my/weeks/#{series_weeks(:chloe_dec_26_holiday).id}", false ],
                 said(words(lisa, "week_skipped", series: saturdays, data: { date: "2026-12-26", usual_date: "2026-12-26", reason: "holiday" }))
    assert_nil words(lisa, "week_skipped", series: saturdays, data: { date: "2026-12-05", usual_date: "2026-12-05" }), "no skipped week, nothing to push"

    # The coach's links.
    link = { starts_at: "2026-12-19T09:00:00+08:00", learner_name: "Chloe", payer_name: "Lisa Moh" }
    assert_equal [ "Lesson link accepted", "Lisa accepted Chloe's lesson on Sat 19 Dec, 9:00 am.", "/lessons/#{lesson.id}", false ],
                 said(words(daniel, "link_confirmed", lesson: lesson, data: link))
    assert_equal [ "Lesson link accepted", "Lisa accepted Chloe's weekly lesson, Saturdays at 11:00 am, from Sat 12 Dec.", "/lessons/#{lessons(:chloe_today).id}", false ],
                 said(words(daniel, "link_confirmed", series: saturdays, data: link.merge(starts_at: "2026-12-12T11:00:00+08:00")))
    assert_equal [ "Lesson link declined", "Lisa declined Chloe's lesson on Sat 19 Dec, 9:00 am.", "/lessons/#{lesson.id}", false ],
                 said(words(daniel, "link_declined", lesson: lesson, data: link.merge(line: "Lisa declined Chloe's lesson on Sat 19 Dec, 9:00 am.")))
    assert_equal [ "Lesson link closed", "Your lesson link for Chloe on Sat 19 Dec, 9:00 am has closed: someone else booked that time.", "/lessons/#{lesson.id}", false ],
                 said(words(daniel, "link_taken", lesson: lesson, data: link.merge(learner_name: "Chloe Moh")))
    assert_equal [ "Lesson link not accepted in time", "Lisa didn't accept the lesson on Sat 19 Dec, 9:00 am in time, so it wasn't booked.", "/lessons/#{lesson.id}", false ],
                 said(words(daniel, "link_expired", lesson: lesson, data: { starts_at: link[:starts_at], weekly: false, student_name: "Lisa Moh" }))
    assert_equal [ "Weekly lesson not accepted in time", "Nobody accepted your weekly lesson, Saturdays at 9:00 am, in time, so none of its lessons are booked. " \
                                                         "Send a new link if you still want it.", "/schedule", false ],
                 said(words(daniel, "link_expired", series: saturdays, data: { starts_at: link[:starts_at], weekly: true }))
  end

  test "moving a lesson: the side that asked hears the answer, the family hears the coach give it up, the paying parent what the other parent did" do
    travel_to now
    lesson = chloe_lesson
    RescheduleRequest.create!(lesson: lesson, requested_by: lisa, answered_by: daniel, scope: "this_lesson", status: "accepted",
                              new_starts_at: t("2026-12-20 10:00"), new_ends_at: t("2026-12-20 11:00"), answered_at: t("2026-12-12 08:00"))
    asked = { starts_at: "2026-12-20T10:00:00+08:00", lesson_starts_at: "2026-12-19T09:00:00+08:00" }
    family = "/my/lessons/#{lesson.id}"
    coach_side = "/lessons/#{lesson.id}"

    assert_equal [ "Lesson moved to Sun 20 Dec", "Daniel accepted the new time for Chloe's lesson: Sun 20 Dec, 10:00 am.", family, false ],
                 said(words(lisa, "reschedule_accepted", lesson: lesson, data: asked))
    assert_equal [ "Lesson moved to Sun 20 Dec", "Daniel accepted the new time for the lesson with Chloe: Sun 20 Dec, 10:00 am.", coach_side, false ],
                 said(words(daniel, "reschedule_accepted", lesson: lesson, data: asked))
    assert_equal [ "Lesson stays on Sat 19 Dec", "Daniel declined the new time, so Chloe's lesson stays on Sat 19 Dec, 9:00 am.", family, false ],
                 said(words(lisa, "reschedule_declined", lesson: lesson, data: asked))
    assert_equal [ "Lesson stays on Sat 19 Dec", "Lisa declined the new time, so the lesson with Chloe stays on Sat 19 Dec, 9:00 am.", coach_side, false ],
                 said(words(daniel, "reschedule_declined", lesson: lesson, data: asked))
    # A student of their own: the one who answered isn't named twice.
    own = create_confirmed(learner: :marcus, starts_at: t("2026-12-21 09:00"), ends_at: t("2026-12-21 10:00"))
    RescheduleRequest.create!(lesson: own, requested_by: daniel, answered_by: users(:marcus), scope: "this_lesson", status: "accepted",
                              new_starts_at: t("2026-12-20 10:00"), new_ends_at: t("2026-12-20 11:00"), answered_at: t("2026-12-12 08:00"))
    assert_equal "Marcus accepted the new time for the lesson: Sun 20 Dec, 10:00 am.",
                 words(daniel, "reschedule_accepted", lesson: own, data: asked).then { said(_1)[1] }
    assert_equal "Marcus declined the new time, so the lesson stays on Mon 21 Dec, 9:00 am.",
                 words(daniel, "reschedule_declined", lesson: own, data: asked).then { said(_1)[1] }
    assert_equal [ "Lesson stays on Sat 19 Dec", "Daniel didn't answer in time, so Chloe's lesson stays on Sat 19 Dec, 9:00 am.", family, false ],
                 said(words(lisa, "reschedule_lapsed", lesson: lesson, data: asked))
    assert_equal [ "Lesson stays on Sat 19 Dec", "Lisa didn't answer in time, so the lesson with Chloe stays on Sat 19 Dec, 9:00 am.", coach_side, false ],
                 said(words(daniel, "reschedule_lapsed", lesson: lesson, data: asked))
    assert_equal [ "Lesson stays on Sat 19 Dec", "Daniel can't move Chloe's lesson to Sun 20 Dec, 10:00 am any more, so it stays on Sat 19 Dec, 9:00 am.", family, false ],
                 said(words(lisa, "reschedule_withdrawn", lesson: lesson, data: asked))

    changed = ->(change, more = {}) do
      words(lisa, "lesson_changed_by_parent", lesson: lesson, data: { starts_at: "2026-12-19T09:00:00+08:00", change: change, parent_name: "Tom Moh",
                                                                       learner_name: "Chloe" }.merge(more))
    end
    assert_equal [ "Tom changed Chloe's lesson", "Tom cancelled Chloe's lesson on Sat 19 Dec, 9:00 am.", family, false ], said(changed.("cancelled"))
    assert_equal "Tom cancelled Chloe's lesson on Sat 19 Dec, 9:00 am. It was a late cancellation, so the lesson is charged.",
                 changed.("cancelled", lessons: [ { charged: true } ]).body
    assert_equal "Tom cancelled Chloe's lesson on Sat 19 Dec, 9:00 am. It was less than 24 hours before the lesson, so you pay S$80 and get no credit.",
                 changed.("cancelled", lessons: [ { charged: true } ],
                                       cost_line: "It was less than 24 hours before the lesson, so you pay S$80 and get no credit.").body
    assert_equal "Tom asked Daniel to move Chloe's lesson on Sat 19 Dec, 9:00 am to Sun 20 Dec, 10:00 am.",
                 changed.("asked_to_move", new_starts_at: "2026-12-20T10:00:00+08:00").body
    assert_equal "Tom asked Daniel to move Chloe's lesson on Sat 19 Dec, 9:00 am to one of 2 new times.",
                 changed.("asked_to_move", new_starts_at: "2026-12-20T10:00:00+08:00", times: [ {}, {} ]).body
    assert_equal "Tom accepted Daniel's new time for Chloe's lesson: Sun 20 Dec, 10:00 am.", changed.("accepted_move", new_starts_at: "2026-12-20T10:00:00+08:00").body
    assert_equal "Tom declined Daniel's new time for Chloe's lesson on Sat 19 Dec, 9:00 am.", changed.("declined_move").body
    assert_equal "Tom took back the request for Chloe's lesson on Sat 19 Dec, 9:00 am.", changed.("took_back").body
    assert_equal "Tom asked Daniel for another time instead of Chloe's skipped lesson on Sat 12 Dec.",
                 changed.("asked_for_another_time", skipped_date: "2026-12-12").body
  end

  test "a coach's cancellation names the lesson, for the weather and when the student asked too, never \"this lesson\"" do
    travel_to now
    Lessons::CancelByCoach.new(coach, today, reason: "weather", scope: "this_lesson", now: now).call
    weather = Words.for(Notification.find_by!(kind: "lesson_cancelled_by_coach", lesson: today))
    assert_equal [ "Your lesson on Sat 12 Dec is cancelled", "/my/lessons/#{today.id}", false ], [ weather.title, weather.address, weather.alarm ]
    assert_match(/\ADaniel cancelled your lesson on Sat 12 Dec, 9:00 am for the weather\. /, weather.body)

    asked = chloe_lesson
    Lessons::CancelByCoach.new(coach, asked, reason: "student_asked", scope: "this_lesson", now: now).call
    body = Words.for(Notification.find_by!(kind: "lesson_cancelled_by_coach", lesson: asked)).body
    assert_match(/\ADaniel cancelled Chloe's lesson on Sat 19 Dec, 9:00 am because you asked\. /, body)
    [ weather.body, body ].each { assert_no_match(/this lesson/, _1) }
  end

  test "a weekly lesson the coach ends says that it has stopped, also with one lesson on the calendar" do
    travel_to now
    last = Lesson.joins(:recurring_series).where(coach_profile: coach, status: "confirmed", recurring_series: { status: "active" })
                 .where("lessons.starts_at > ?", now).where(learner: learners(:chloe)).order(:starts_at).last
    Lessons::CancelByCoach.new(coach, last, reason: "other", detail: "cant_make_it", scope: "all_later", now: now).call
    words = Words.for(Notification.find_by!(kind: "lesson_cancelled_by_coach", lesson: last))
    assert_equal "Chloe's weekly lessons stop from #{Copy.day(last.starts_at)}", words.title
    assert_match(/\ADaniel cancelled Chloe's lesson on #{Copy.day_time(last.starts_at)}\. Nothing is charged\..* Daniel's reason: No longer able to make it\. The weekly lessons have stopped\./, words.body)
    assert_no_match(/later/, words.body)
  end

  test "a lesson cancelled, credit given back, weather and a coach who didn't show up, as the lesson page says them" do
    travel_to now
    lesson = chloe_lesson
    Lessons::CancelByCoach.new(coach, lesson, reason: "other", note: "Sick", scope: "this_lesson", now: now).call
    assert_equal [ "Chloe's lesson on Sat 19 Dec is cancelled", "Daniel cancelled Chloe's lesson on Sat 19 Dec, 9:00 am. Nothing is charged. Daniel's reason: Sick",
                   "/my/lessons/#{lesson.id}", false ], said(Words.for(Notification.find_by!(kind: "lesson_cancelled_by_coach", lesson: lesson)))

    sunday = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-13 09:00"), ends_at: t("2026-12-13 10:00"))
    Lessons::CancelByStudent.new(lisa, sunday, scope: "this_lesson", now: now).call
    assert_equal [ "Lesson cancelled", "Lisa cancelled Chloe's lesson on Sun 13 Dec, 9:00 am. Lisa isn't charged.", "/lessons/#{sunday.id}", false ],
                 said(Words.for(Notification.find_by!(kind: "lesson_cancelled_by_student", lesson: sunday)))
    assert_equal [ "Weekly lessons cancelled", "Chloe's weekly lessons with Daniel stop from Sun 13 Dec.", "/my/lessons", false ],
                 said(words(lisa, "series_cancelled_by_student", lesson: sunday))

    on_sunday = "/my/lessons/#{sunday.id}"
    assert_equal [ "Late cancellation waived", "1 h of credit comes back for Chloe's lesson on Sun 13 Dec. It pays for booked or new lessons with Daniel.", on_sunday, false ],
                 said(words(lisa, "cancellation_waived", lesson: sunday, data: { minutes: 60, previous_minutes: nil }))
    assert_equal [ "Credit changed", "Daniel changed the credit given back for Chloe's lesson on Sun 13 Dec to 30 min of credit.", on_sunday, false ],
                 said(words(lisa, "cancellation_waived", lesson: sunday, data: { minutes: 30, previous_minutes: 60 }))
    assert_equal [ "Credit taken back", "Daniel took back the credit given back for Chloe's lesson on Sun 13 Dec.", on_sunday, false ],
                 said(words(lisa, "lesson_credit_given", lesson: sunday, data: { minutes: 0, previous_minutes: 60 }))
    assert_equal [ "Credit given back", "30 min of credit comes back for your lesson on Sat 12 Dec. It pays for booked or new lessons with Daniel.", "/my/lessons/#{today.id}", false ],
                 said(words(marcus, "weather_waived", lesson: today, data: { minutes: 30 }))

    on_today = "/my/lessons/#{today.id}"
    assert_nil words(marcus, "weather_reported", lesson: today), "no report, nothing to push"
    assert_equal "Daniel said no to the weather report for your lesson on Sat 12 Dec, so the lesson goes ahead as booked.",
                 words(marcus, "weather_report_declined", lesson: today, data: { answered: true }).body, "before the lesson starts"
    travel_to t("2026-12-12 09:30")
    Weather::Report.new(coach, today, stopped_at: t("2026-12-12 09:20"), now: Time.current).call
    assert_equal [ "Weather stopped play", "Daniel reported that weather stopped play at 9:20 am in your lesson on Sat 12 Dec: 30 min played. " \
                                           "30 min of credit comes back for booked or new lessons with Daniel.", on_today, false ],
                 said(Words.for(Notification.find_by!(kind: "weather_reported", lesson: today)))
    assert_equal [ "Weather report accepted", "Daniel didn't answer the weather report for your lesson on Sat 12 Dec in time, so it is accepted. " \
                                              "Weather stopped play at 9:20 am: 30 min played. 0.5 credits refunded, 0.5 left for booked or new lessons with Daniel.", on_today, false ],
                 said(words(marcus, "weather_report_accepted", lesson: today, data: { answered: false }))
    assert_equal "Daniel agreed to the weather report for your lesson on Sat 12 Dec. Weather stopped play at 9:20 am: 30 min played. " \
                 "0.5 credits refunded, 0.5 left for booked or new lessons with Daniel.", words(marcus, "weather_report_accepted", lesson: today, data: { answered: true }).body
    assert_equal [ "Weather report not accepted", "Daniel said no to the weather report for your lesson on Sat 12 Dec, so the lesson is charged in full. " \
                                                  "If you disagree, you can report it for 48 hours after the lesson.", on_today, false ],
                 said(words(marcus, "weather_report_declined", lesson: today, data: { answered: true }))

    assert_equal [ "No-show report taken back", "Marcus took back the report that you didn't show up for the lesson on Sat 12 Dec, 9:00 am. " \
                                                "The lesson stays as booked.", "/lessons/#{today.id}", false ], said(words(daniel, "no_show_withdrawn", lesson: today))
    assert_equal [ "No-show report accepted", "You didn't answer Marcus's report in time, so the lesson on Sat 12 Dec, 9:00 am is cancelled and you aren't paid. " \
                                              "If you disagree, you can report it for 48 hours after the lesson.",
                   "/lessons/#{today.id}", false ], said(words(daniel, "no_show_accepted", lesson: today, data: { answered: false }))
    assert_equal [ "No-show report declined", "Daniel says your lesson on Sat 12 Dec, 9:00 am went ahead, so it is charged in full. " \
                                              "If you disagree, you can report it for 48 hours after the lesson.", on_today, false ],
                 said(words(marcus, "no_show_declined", lesson: today, data: { answered: true }))

    # The one he didn't come to was paid with an hour of credit, which comes back.
    missed = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-12 07:00"), ends_at: t("2026-12-12 08:00"))
    give_credit(lisa, 60)
    missed.update!(reserved_credit_minutes: 60)
    travel_to t("2026-12-12 07:10")
    NoShows::Report.new(lisa, missed, now: Time.current).call
    travel_to t("2026-12-13 00:05")
    NoShows::Answer.new(missed, agree: true, now: Time.current).call
    assert_equal [ "No-show report accepted", "Daniel didn't answer in time. Chloe's lesson on Sat 12 Dec, 7:00 am was cancelled because Daniel didn't show up. " \
                                              "Nothing is charged. 1 credit refunded.", "/my/lessons/#{missed.id}", false ],
                 said(Words.for(Notification.find_by!(kind: "no_show_accepted", lesson: missed, user: lisa)))
  end

  test "a disagreement going on and decided, HiCoach changing a lesson and Google Calendar: each side hears it on its own screen" do
    travel_to now
    done = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-05 09:00"), ends_at: t("2026-12-05 10:00"), status: "completed")
    family = "/my/lessons/#{done.id}/disagreement"
    coach_side = "/lessons/#{done.id}"

    assert_equal [ "Disagreement", "Lisa sent their side about the lesson with Chloe on Sat 5 Dec, 9:00 am. HiCoach has both sides and decides next.", coach_side, false ],
                 said(words(daniel, "lesson_disagreement_answered", lesson: done, data: { by: "Lisa Moh" }))
    assert_equal [ "Disagreement", "Daniel sent their side about Chloe's lesson on Sat 5 Dec, 9:00 am. HiCoach has both sides and decides next.", family, false ],
                 said(words(lisa, "lesson_disagreement_answered", lesson: done, data: { by: "Daniel Reyes" }))
    assert_equal [ "Disagreement", "Lisa added photos or PDFs about the lesson with Chloe on Sat 5 Dec, 9:00 am.", coach_side, false ],
                 said(words(daniel, "lesson_disagreement_files_added", lesson: done, data: { by: "Lisa Moh" }))
    assert_equal [ "Disagreement", "Daniel added photos or PDFs about Chloe's lesson on Sat 5 Dec, 9:00 am.", family, false ],
                 said(words(lisa, "lesson_disagreement_files_added", lesson: done, data: { by: "Daniel Reyes" }))
    assert_nil words(lisa, "lesson_disagreement_decided", lesson: done), "not decided, nothing to push"
    Disagreement.create!(lesson: done, opened_by: lisa, side: "student", opened_at: t("2026-12-06 09:00"), reason: "The lesson was short",
                         decided_at: t("2026-12-11 09:00"), outcome: "unchanged", decision: "The lesson went ahead in full.")
    assert_equal [ "Disagreement decided", "Chloe's lesson on Sat 5 Dec, 9:00 am: HiCoach looked into it and the lesson stays as it is.", family, false ],
                 said(words(lisa, "lesson_disagreement_decided", lesson: done))
    assert_equal [ "Disagreement decided", "The lesson with Chloe on Sat 5 Dec, 9:00 am: HiCoach looked into it and the lesson stays as it is.", coach_side, false ],
                 said(words(daniel, "lesson_disagreement_decided", lesson: done))
    assert_nil words(lisa, "refund_failed", lesson: done), "no refund failed"

    moved = { scope: "this_lesson", lessons: [], skipped_dates: [], starts_at: "2026-12-12T10:00:00+08:00", ends_at: "2026-12-12T11:30:00+08:00",
              location_name: "Kallang Tennis Centre", was_starts_at: "2026-12-12T09:00:00+08:00", was_ends_at: "2026-12-12T10:00:00+08:00",
              was_location_name: "Farrer Park Tennis Centre" }
    assert_equal [ "Lesson on Sat 12 Dec changed", "HiCoach changed your lesson on Sat 12 Dec, 9:00 am: it is now on Sat 12 Dec, 10:00 am, 1 h 30 min long, " \
                                                "and at Kallang Tennis Centre.", "/my/lessons/#{today.id}", false ],
                 said(words(marcus, "lesson_changed_by_hicoach", lesson: today, data: moved))
    assert_equal "HiCoach changed the lesson with Marcus on Sat 12 Dec, 9:00 am: it is now at Kallang Tennis Centre. The later lessons change with it.",
                 words(daniel, "lesson_changed_by_hicoach", lesson: today, data: moved.merge(scope: "all_later", starts_at: moved[:was_starts_at],
                                                                                            ends_at: moved[:was_ends_at])).body

    # The distance charge that changes with the place, for whoever pays.
    charge = moved.merge(starts_at: moved[:was_starts_at], ends_at: moved[:was_ends_at])
    said_of = ->(**more) { words(marcus, "lesson_changed_by_hicoach", lesson: today, data: charge.merge(more)).body.split("Kallang Tennis Centre. ").last }
    assert_equal "There is no distance charge now. It was S$10.", said_of.(was_surcharge_cents: 1000, surcharge_cents: 0)
    assert_equal "The later lessons change with it. The distance charge is now S$30 a lesson. It was S$10.",
                 said_of.(scope: "all_later", was_surcharge_cents: 1000, surcharge_cents: 3000)
    assert_equal "The later lessons change with it. The distance charge for the later lessons is now S$30 a lesson.",
                 said_of.(scope: "all_later", was_surcharge_cents: 0, surcharge_cents: 3000, surcharge_later_only: true)

    # Another court at the same place. Only those who read it on the lesson's page have it in the words.
    court = moved.merge(starts_at: moved[:was_starts_at], ends_at: moved[:was_ends_at], was_location_name: "Kallang Tennis Centre",
                        was_location_detail: "Court 2", location_detail: "Court 3")
    body = ->(user, data) { words(user, "lesson_changed_by_hicoach", lesson: today, data: data).body }
    assert_equal "HiCoach changed your lesson on Sat 12 Dec, 9:00 am: it is now at Kallang Tennis Centre · Court 3.", body.(marcus, court)
    assert_equal "HiCoach changed the lesson with Marcus on Sat 12 Dec, 9:00 am: it is now at Kallang Tennis Centre · Court 3.", body.(daniel, court)
    assert_equal "HiCoach changed your lesson on Sat 12 Dec, 9:00 am: it is now at Kallang Tennis Centre.", body.(marcus, court.merge(location_detail: nil))
    stranger = body.(lisa, court)
    assert_no_match(/Court/, stranger)
    assert_no_match(/it is now/, stranger)

    place = { starts_at: "2026-12-12T09:00:00+08:00", lessons: 1, coach_name: "Daniel Reyes", location_name: "Kallang Tennis Centre",
              location_detail: "Court 3", was_location_name: "Farrer Park Tennis Centre" }
    assert_equal [ "Place changed for Sat 12 Dec", "Daniel changed the place of your lesson on Sat 12 Dec, 9:00 am: it is now at Kallang Tennis Centre · Court 3.",
                   "/my/lessons/#{today.id}", false ], said(words(marcus, "lesson_place_changed", lesson: today, data: place))
    where = ->(**changes) { words(marcus, "lesson_place_changed", lesson: today, data: place.merge(changes)).body }
    assert_equal "Daniel set the place of your lesson on Sat 12 Dec, 9:00 am and 2 later lessons: they are now at Kallang Tennis Centre · Court 3.",
                 where.(lessons: 3, was_location_name: nil)
    assert_equal "Daniel removed the place from your lesson on Sat 12 Dec, 9:00 am. Message Daniel to agree where to meet.",
                 where.(location_name: nil, location_detail: nil)

    put_back = { line: "Your lesson with Marcus Tan on Sat 12 Dec, 9:00 am was put back.", record_type: "Lesson", record_id: today.id }
    assert_equal [ "Back in your Google Calendar", "Your lesson with Marcus Tan on Sat 12 Dec, 9:00 am was put back.", "/lessons/#{today.id}", false ],
                 said(words(daniel, "calendar_event_restored", lesson: today, data: put_back))
    assert_equal "/my/lessons/#{today.id}", words(marcus, "calendar_event_restored", lesson: today, data: put_back).address
    assert_nil words(daniel, "calendar_event_restored", data: put_back.merge(record_type: "GroupClass", record_id: SecureRandom.uuid)), "class gone"
    assert_equal "Back in your Google Calendar", words(daniel, "calendar_event_restored", lesson: today, data: put_back.merge(calendar: "google")).title
    assert_equal "Back in your Apple Calendar", words(daniel, "calendar_event_restored", lesson: today, data: put_back.merge(calendar: "iphone")).title
  end

  test "group classes: the coach hears who joined or left, the family that a class or a place is cancelled" do
    travel_to now
    group_class = clinic
    place = group_class.places.sole
    about = { group_class_id: group_class.id, title: "Beginners' clinic", starts_at: "2026-12-16T08:00:00+08:00" }
    coach_side = "/classes/#{group_class.id}"
    family = "/my/classes/#{group_class.id}"

    assert_equal [ "Class joined", "Marcus joined Beginners' clinic on Wed 16 Dec, 8:00 am. 1 of 4 places taken.", coach_side, false ],
                 said(Words.for(Notification.find_by!(kind: "class_joined")))
    assert_equal "Marcus got a place in Beginners' clinic on Wed 16 Dec, 8:00 am from the waiting list. 2 of 4 places taken.",
                 words(daniel, "class_joined", data: about.merge(learner_names: [ "Marcus Tan" ], waiting_list: true, joined: 2, capacity: 4)).body
    assert_equal "Marcus joined Beginners' clinic every week from Wed 16 Dec, 8:00 am. 2 of 4 places taken.",
                 words(daniel, "class_joined", data: about.merge(learner_names: [ "Marcus Tan" ], every_week: true, joined: 2, capacity: 4)).body
    assert_equal "Chloe and Marcus joined Beginners' clinic, paying monthly, from Wed 16 Dec. 2 of 4 places taken.",
                 words(daniel, "class_joined", data: about.merge(learner_names: [ "Chloe", "Marcus Tan" ], pays_monthly: true, joined: 2, capacity: 4)).body
    assert_equal [ "Class closed", "Someone booked Wed 16 Dec, 8:00 am with you before anyone joined Beginners' clinic, so the class is closed.", coach_side, false ],
                 said(words(daniel, "class_taken", data: about))

    left = about.merge(learner_name: "Chloe", payer_name: "Lisa Moh", joined: 1, capacity: 4)
    assert_equal [ "Class place cancelled", "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled. Chloe cancelled late, and Lisa pays S$50. " \
                                            "1 of 4 places taken.",
                   coach_side, false ], said(words(daniel, "class_left", data: left.merge(late_charge_cents: 5000)))
    assert_equal "Chloe's place in Beginners' clinic is cancelled from Wed 16 Dec on. 1 of 4 places taken.",
                 words(daniel, "class_left", data: left.merge(every_week: true)).body
    assert_equal "Chloe has cancelled the entire series of Beginners' clinic. Chloe's place is kept until Thu 31 Dec, which is paid for.",
                 words(daniel, "class_left", data: left.merge(every_week: true, last_day: "2026-12-31")).body
    assert_equal "HiCoach cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. Nothing is charged. 1 of 4 places taken.",
                 words(daniel, "class_left", data: left.merge(account_switched_off: true)).body
    started = left.merge(for_everyone: true)
    assert_equal [ "Class on Wed 16 Dec is cancelled", "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled for everyone. Chloe, who started it, cancelled. Nobody is charged.",
                   coach_side, false ], said(words(daniel, "class_left", data: started))
    assert_equal "Beginners' clinic is cancelled for everyone from Wed 16 Dec on. Chloe, who started it, cancelled late, and Lisa pays S$50.",
                 words(daniel, "class_left", data: started.merge(every_week: true, late_charge_cents: 5000)).body
    assert_equal "Beginners' clinic is cancelled for everyone from Wed 16 Dec on. HiCoach cancelled the place of Chloe, who started it. Nobody is charged.",
                 words(daniel, "class_left", data: started.merge(every_week: true, account_switched_off: true)).body
    assert_equal [ "Class on Wed 16 Dec is cancelled", "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled: fewer than 2 students had joined by 8 pm the night before. " \
                                      "Nobody was charged.", coach_side, false ],
                 said(words(daniel, "class_too_few", data: about.merge(joined: 1, min_students: 2, check: "night_before")))
    assert_equal "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled: fewer than 2 students were in it when your cancellation window closed. Nobody was charged.",
                 words(daniel, "class_too_few", data: about.merge(joined: 1, min_students: 2, check: "window")).body
    assert_equal [ "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled: nobody had joined by 8 pm the night before. Nobody was charged.",
                   "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled: nobody was in it when your cancellation window closed. Nobody was charged." ],
                 %w[night_before window].map { words(daniel, "class_too_few", data: about.merge(joined: 0, min_students: 1, check: _1)).body }

    assert_equal [ "Class on Wed 16 Dec is cancelled", "Beginners' clinic is cancelled on Wed 16 Dec, 8:00 am.", family, false ],
                 said(words(marcus, "class_cancelled", data: about.merge(starts_at: [ "2026-12-16T08:00:00+08:00" ], every_week: false)))
    assert_equal [ "Class cancelled from Wed 16 Dec", "Beginners' clinic is cancelled from Wed 16 Dec on.", family, false ],
                 said(words(marcus, "class_cancelled", data: about.merge(starts_at: [ "2026-12-16T08:00:00+08:00", "2026-12-23T08:00:00+08:00" ], every_week: true)))
    two = [ "2026-12-16T08:00:00+08:00", "2026-12-16T18:00:00+08:00" ]
    on_days = ->(starts) { words(marcus, "class_cancelled", data: about.merge(starts_at: starts, every_week: false)).body }
    assert_equal "Beginners' clinic is cancelled on Wed 16 Dec.", on_days.call(two), "two classes on one day: the day is said once"
    assert_equal "Beginners' clinic is cancelled on Wed 16 Dec and Wed 23 Dec.", on_days.call(two + [ "2026-12-23T08:00:00+08:00" ])
    # A parent reads whose class it is.
    cancelled = about.merge(starts_at: [ "2026-12-16T08:00:00+08:00" ], every_week: false)
    assert_equal "Chloe's class, Beginners' clinic, is cancelled on Wed 16 Dec, 8:00 am.",
                 words(lisa, "class_cancelled", data: cancelled.merge(learner_names: [ "Chloe" ])).body
    assert_equal "Your and Chloe's class, Beginners' clinic, is cancelled on Wed 16 Dec, 8:00 am.",
                 words(lisa, "class_cancelled", data: cancelled.merge(learner_names: [ "Lisa Moh", "Chloe" ])).body
    assert_equal "Beginners' clinic is cancelled on Wed 16 Dec, 8:00 am.",
                 words(marcus, "class_cancelled", data: cancelled.merge(learner_names: [ "Marcus Tan" ])).body
    assert_equal "Beginners' clinic is cancelled, so its waiting list has ended.",
                 words(marcus, "class_wait_ended", data: about.merge(every_week: true, learner_names: [ "Marcus Tan" ])).body
    assert_equal [ "Class place cancelled late", "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am was cancelled after free cancellation ended, " \
                                                 "so you pay S$50 for it. If the class still fills up, you pay nothing.", family, false ],
                 said(words(lisa, "class_late_charge", data: about.merge(place_id: place.id, learner_name: "Chloe", amount_cents: 5000)))
    assert_equal "Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am was cancelled after free cancellation ended, so you pay S$50 for it. " \
                 "The class is cancelled for everyone.",
                 words(lisa, "class_late_charge", data: about.merge(place_id: place.id, learner_name: "Chloe", amount_cents: 5000, for_everyone: true)).body
    assert_equal "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am after free cancellation ended, so you pay S$50 for it. " \
                 "If the class still fills up, you pay nothing.",
                 words(lisa, "class_late_charge", data: about.merge(place_id: place.id, learner_name: "Chloe", amount_cents: 5000, parent_name: "Tom Lee")).body
    by_tom = about.merge(learner_name: "Chloe", parent_name: "Tom Lee", every_week: false, charged: false)
    assert_equal [ "Tom cancelled Chloe's class", "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. Nothing is charged.", "/my/home", false ],
                 said(words(lisa, "class_left_by_parent", data: by_tom))
    assert_equal "Tom cancelled Chloe's place in Beginners' clinic on Wed 16 Dec and Wed 23 Dec. Nothing is charged.",
                 words(lisa, "class_left_by_parent", data: by_tom.merge(starts_at: [ "2026-12-16T08:00:00+08:00", "2026-12-23T08:00:00+08:00" ])).body
    assert_equal "Tom cancelled Chloe's place in Beginners' clinic from Wed 16 Dec on. Chloe started the class, so it is cancelled for everyone.",
                 words(lisa, "class_left_by_parent", data: by_tom.merge(every_week: true, for_everyone: true, charged: true)).body
    assert_equal [ "Class place taken", "Someone else took Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am, so you pay nothing for it.", "/my/home", false ],
                 said(words(lisa, "class_place_taken", data: about.merge(place_id: place.id, learner_name: "Chloe")))
    assert_equal "Tom took back Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am, so you pay nothing for it.",
                 words(lisa, "class_place_taken", data: about.merge(place_id: place.id, learner_name: "Chloe", back_by: "Tom Lee")).body
    assert_equal [ "Waiting list closed", "Beginners' clinic on Wed 16 Dec, 8:00 am is cancelled, so its waiting list has ended for Chloe.", "/my/home", false ],
                 said(words(lisa, "class_wait_ended", data: about.merge(every_week: false, learner_names: [ "Chloe" ])))

    ending = about.merge(starts_at: "2027-01-06T08:00:00+08:00", learner_name: "Chloe", amount_cents: 6000, hold_on: "2026-12-31")
    rest = "When the class ends you pay the price for the number of students in it, and the rest goes back to your card."
    assert_equal [ "You pay for each class from Wed 6 Jan",
                   "The month paid for doesn't cover Beginners' clinic on Wed 6 Jan, 8:00 am. Chloe keeps the place, and each class from then on is " \
                   "paid for on its own. We hold S$60 on your card on Thu 31 Dec. #{rest}", family, false ],
                 said(words(lisa, "class_month_ending", data: ending))
    assert_equal "The month paid for doesn't cover Beginners' clinic on Wed 6 Jan, 8:00 am. You keep your place, and each class from then on is " \
                 "paid for on its own. We hold S$60 on your card now. #{rest}",
                 words(marcus, "class_month_ending", data: ending.merge(learner_name: marcus.name, hold_on: nil)).body

    assert_nil words(marcus, "class_weather_stopped", data: about.merge(place_id: place.id)), "weather didn't stop it, nothing to push"
    group_class.update!(weather_stopped_at: t("2026-12-16 08:20"), weather_played_minutes: 30)
    message = words(marcus, "class_weather_stopped", data: about.merge(place_id: place.id))
    assert_equal [ "Weather stopped your class", family, false ], [ message.title, message.address, message.alarm ]
    assert_equal "Beginners' clinic on Wed 16 Dec: #{GroupClasses::WeatherStop.student_line(group_class, [ place ], marcus)}", message.body
  end

  test "money: the price email's words, a payment disputed, a withdrawal, a distance charge, packages and credit" do
    travel_to now
    assert_equal [ "Daniel's price for tennis is going up", "Chloe's weekly lesson on Saturdays at 11:00 am goes up from S$80 an hour to S$90 an hour from Sat 2 Jan. " \
                                                            "If you don't want the new price, you can cancel your weekly lessons free. Only a lesson already " \
                                                            "inside Daniel's cancellation window is still charged.", "/my/lessons", false ],
                 said(words(lisa, "price_rise", series: saturdays, data: { rate_cents: 9000, previous_rate_cents: 8000, starts_on: "2027-01-02" }))
    assert_equal [ "Daniel's price for tennis is going down", "Chloe's weekly lesson on Saturdays at 11:00 am goes down to S$70 an hour from the next lesson.",
                   "/my/lessons", false ], said(words(lisa, "price_drop", series: saturdays, data: { rate_cents: 7000, previous_rate_cents: 8000 }))
    assert_equal [ "Daniel's price rise for tennis is off", "The rise to S$90 an hour we told you about is off. Chloe's weekly lesson on Saturdays at 11:00 am " \
                                                            "stays at S$80 an hour.", "/my/lessons", false ],
                 said(words(lisa, "price_rise_cancelled", series: saturdays, data: { rate_cents: 8000, cancelled_rate_cents: 9000 }))
    assert_equal [ "Daniel's rate for tennis has gone up", "Daniel's rate for tennis is now S$90 an hour for new bookings. It was S$80 an hour. Daniel has kept " \
                                                           "Chloe's weekly lesson on Saturdays at 11:00 am at S$80 an hour.", "/my/lessons", false ],
                 said(words(lisa, "price_rise_kept", series: saturdays, data: { rate_cents: 8000, new_booking_rate_cents: 9000, previous_new_booking_rate_cents: 8000 }))
    assert_equal "Daniel's rate for tennis is now S$90 an hour for new bookings. It was S$80 an hour. Lessons you've already booked or asked for keep their price.",
                 words(marcus, "rate_rise_for_new_bookings", data: { sport_id: sports(:tennis).id, rate_cents: 9000, previous_rate_cents: 8000,
                                                                     lessons: [ { lesson_id: today.id, starts_at: today.starts_at.iso8601, rate_cents: 8000 } ] }).body

    taken = { starts_at: "2026-12-12T09:00:00+08:00", amount_cents: 8000, student_name: "Marcus Tan" }
    assert_equal [ "Payment for Sat 12 Dec disputed", "Marcus disputed this payment and the bank took it back. S$80 is off your wallet, and goes back if the dispute is won.",
                   "/lessons/#{today.id}", false ], said(words(daniel, "lesson_charge_disputed", lesson: today, data: taken))
    assert_equal [ "Payment for Sat 12 Dec back", "Marcus disputed this payment and the bank gave it back. S$80 is back in your wallet.", "/wallet", false ],
                 said(words(daniel, "lesson_dispute_returned", data: taken))
    assert_equal [ "Payment for Sat 12 Dec back in your wallet", "Marcus's bank took this payment back, but S$80 of it comes from HiCoach and not from you. That is back in your wallet.",
                   "/wallet", false ], said(words(daniel, "lesson_dispute_returned", data: taken.merge(covered: true)))
    paid = { amount_cents: 123_450, bank_account: "DBS account ending 1234" }
    assert_equal [ "Withdrawal paid", "S$1,234.50 was paid to your DBS account ending 1234.", "/wallet", false ], said(words(daniel, "payout_paid", data: paid))
    assert_equal [ "Withdrawal not paid", "S$1,234.50 to your DBS account ending 1234 couldn't be paid: check your bank account, and HiCoach will send it again.",
                   "/wallet", false ], said(words(daniel, "payout_failed", data: paid))
    assert_equal [ "Distance charge changed", "Daniel changed the place of your lesson on Sat 12 Dec, 9:00 am and 2 later lessons, so the distance charge is now " \
                                              "S$10 a lesson.", "/my/lessons/#{today.id}", false ],
                 said(words(marcus, "distance_charge_changed", lesson: today, data: { starts_at: "2026-12-12T09:00:00+08:00", lessons: 3, old_cents: 0, new_cents: 1000,
                                                                                    coach_name: "Daniel Reyes" }))
    assert_equal "Daniel changed the place of your lesson on Sat 12 Dec, 9:00 am, so there is no distance charge now. It was S$10.",
                 words(marcus, "distance_charge_changed", lesson: today, data: { starts_at: "2026-12-12T09:00:00+08:00", lessons: 1, old_cents: 1000, new_cents: 0,
                                                                               coach_name: "Daniel Reyes" }).body

    assert_equal "Daniel changed the place of your lesson on Sat 12 Dec, 9:00 am to Kallang Tennis Centre, so the distance charge is now S$10 a lesson.",
                 words(marcus, "distance_charge_changed", lesson: today, data: { starts_at: "2026-12-12T09:00:00+08:00", lessons: 1, old_cents: 0, new_cents: 1000,
                                                                               coach_name: "Daniel Reyes", location_name: "Kallang Tennis Centre" }).body

    package = { purchase_id: "p1", coach_name: "Daniel Reyes", hours: 10, sport_name: "Tennis" }
    assert_equal [ "Package bought", "Lisa bought 10 hours of tennis for S$760.", "/wallet", false ],
                 said(words(daniel, "package_bought", data: { payer_name: "Lisa Moh", hours: 10, sport_name: "Tennis", price_cents: 76_000, payout: 70_000 }))
    assert_equal [ "Your package renews soon", "Your 10 hours of tennis with Daniel renews automatically for S$760 when its last hour is booked.", "/my/packages", false ],
                 said(words(lisa, "package_renews_soon", data: package.merge(price_cents: 76_000)))
    assert_equal [ "Your package is nearly used up", "Your 10 hours of tennis with Daniel is down to its last hour. Daniel has changed it since you bought it, " \
                                                     "so you are asked before anything is bought.", "/my/packages", false ],
                 said(words(lisa, "package_renews_soon", data: package.merge(price_cents: 76_000, reason: "price_changed")))
    assert_equal "Your 10 hours of tennis with Daniel is down to its last hour. It needs a saved card to renew.",
                 words(lisa, "package_renews_soon", data: package.merge(price_cents: 76_000, reason: "no_card")).body
    assert_equal [ "Package renewed", "Your 10 hours of tennis with Daniel renewed: S$760 was charged to your card. It paid for 1 lesson you owed. " \
                                      "9 h of credit is left to book with Daniel.", "/my/packages", false ],
                 said(words(lisa, "package_renewed", data: package.merge(price_cents: 76_000, paid_lessons: [ {} ], minutes_left: 540)))
    # Bought again through the package link's screen, which says the card is needed and has its hicoach.app button.
    stopped = ->(reason, link = "https://hicoach.app/p/K7QM4-XP2RD") { words(lisa, "package_renewal_stopped", data: package.merge(reason: reason, link_url: link)) }
    assert_equal [ "Your package with Daniel didn't renew", "Your 10 hours of tennis with Daniel didn't renew. Daniel has changed it. You can buy it again at the new price.",
                   "/my/package-links/K7QM4-XP2RD", false ], said(stopped.("price_changed"))
    shorter = package.merge(reason: "shorter_credit", weeks: 4, weeks_before: 26)
    assert_equal "Your 10 hours of tennis with Daniel is down to its last hour. Bought again, its credit would last 4 weeks, not 26, " \
                 "so you are asked before anything is bought.", words(lisa, "package_renews_soon", data: shorter.merge(price_cents: 76_000)).body
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. Bought again, its credit lasts 4 weeks, not 26. You can buy it again.", "/my/package-links/K7QM4-XP2RD" ],
                 words(lisa, "package_renewal_stopped", data: shorter.merge(link_url: "https://hicoach.app/p/K7QM4-XP2RD")).then { [ _1.body, _1.address ] }
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. You have no saved card. Add a card, then buy it again.", "/my/package-links/K7QM4-XP2RD" ],
                 [ stopped.("no_card").body, stopped.("no_card").address ]
    assert_equal "/my/home", stopped.("no_card", nil).address
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. #{Copy.refusal('account_stopped')}", "/my/home" ],
                 [ stopped.("account_stopped").body, stopped.("account_stopped").address ]
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. Daniel doesn't offer it now.", "/my/home" ],
                 [ stopped.("not_offered").body, stopped.("not_offered").address ]
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. The payment didn't go through, and nothing was charged. You can buy it again.",
                   "/my/package-links/K7QM4-XP2RD" ], [ stopped.("not_finished").body, stopped.("not_finished").address ]
    assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. The payment didn't go through, and nothing was charged.", "/my/home" ],
                 [ stopped.("not_finished", nil).body, stopped.("not_finished", nil).address ]
    not_bought = ->(link) { words(lisa, "package_not_bought", data: package.merge(link_url: link)) }
    assert_equal [ "Your package with Daniel wasn't bought", "The payment for your 10 hours of tennis with Daniel didn't go through, and nothing was charged. " \
                                                             "You can buy it again.", "/my/package-links/K7QM4-XP2RD", false ],
                 said(not_bought.("https://hicoach.app/p/K7QM4-XP2RD"))
    assert_equal [ "The payment for your 10 hours of tennis with Daniel didn't go through, and nothing was charged.", "/my/home" ],
                 [ not_bought.(nil).body, not_bought.(nil).address ]
    assert_equal [ "Your S$300 is going back", "The S$300 you paid for 10 hours of tennis with Daniel gave you no credit. All of it is going back to the card you paid with. " \
                                               "It can take a few days to show.", "/my/packages", false ],
                 said(words(lisa, "package_money_back", data: package.merge(amount_cents: 30_000)))
    waiting = package.merge(reason: "waiting")
    assert_equal [ "Your package with Daniel hasn't renewed yet", "A payment for your 10 hours of tennis with Daniel is still being checked with the bank. " \
                                                                  "Until we know what became of it, nothing more is taken for this package. We tell you then.", "/my/packages", false ],
                 said(words(lisa, "package_renewal_waiting", data: waiting))
    assert_equal [ "Your package with Daniel is paid", "Your payment of S$760 for 10 hours of tennis with Daniel went through, and you have the credit.", "/my/packages", false ],
                 said(words(lisa, "package_renewal_waiting", data: package.merge(reason: "paid", price_cents: 76_000)))
    assert_equal [ "Credit extended", "Your 2 h of tennis credit with Daniel now expires on 31 Mar 2027. It was 31 Jan 2027.", "/my/packages", false ],
                 said(words(lisa, "credit_extended", data: { coach_name: "Daniel Reyes", sport_name: "Tennis", minutes_left: 120, expires_on: "2027-03-31",
                                                             previous_expires_on: "2027-01-31" }))
    ends = ->(**more) do
      words(lisa, "credit_ends_soon", data: { coach_name: "Daniel Reyes", coach_slug: "daniel-reyes", sport_name: "Tennis", minutes_left: 90,
                                              expires_on: "2026-12-26", today: "2026-12-12" }.merge(more))
    end
    assert_equal [ "Your credit expires soon", "1 h 30 min of your tennis credit with Daniel isn't booked yet and expires on Sat 26 Dec. " \
                                               "Book by then to use it. The lesson itself can be later.", "/my/coaches/daniel-reyes/book", false ], said(ends.())
    assert_equal "1 h 30 min of your credit with Daniel isn't booked yet and expires tomorrow, Sat 26 Dec. Book by then to use it. The lesson itself can be later.",
                 ends.(sport_name: nil, today: "2026-12-25").body
    assert_match(/ expires today, Sat 26 Dec\. Book by then/, ends.(today: "2026-12-26").body)
    { "coach_off" => " Daniel isn't taking bookings on HiCoach right now.", "no_times" => " Daniel has no free times to book right now. Message Daniel to set up a lesson.",
      "owed" => " #{Copy.refusal('book_payment_owed')}", "stopped" => "", "blocked" => "" }.each do |why, rest|
      assert_equal [ "1 h 30 min of your tennis credit with Daniel isn't booked yet and expires on Sat 26 Dec.#{rest}", "/my/packages" ],
                   ends.(why_not: why).then { [ _1.body, _1.address ] }
    end
  end

  test "holidays and families: a coach's holiday to the families, a student's to the coach and the family, a parent joining or removed" do
    travel_to now
    christmas = coach_holidays(:daniel_christmas)
    assert_equal [ "Daniel is away", "Daniel is away Thu 24 – Sun 27 Dec. Cancelled Sat 26 Dec. Nothing is charged. Lessons resume Sat 2 Jan.", "/my/lessons", false ],
                 said(words(lisa, "coach_holiday", holiday: christmas, data: { starts_on: "2026-12-24", ends_on: "2026-12-27", resume_on: "2027-01-02",
                                                                              skipped_dates: [ "2026-12-26" ] }))
    assert_equal [ "Daniel's holiday is off", "Daniel removed the holiday from Thu 24 Dec. Back on Sat 26 Dec.", "/my/lessons", false ],
                 said(words(lisa, "coach_holiday_removed", data: { coach_name: "Daniel Reyes", starts_on: "2026-12-24", ends_on: nil, back_dates: [ "2026-12-26" ],
                                                                   cancelled_dates: [] }))
    assert_equal [ "Daniel's holiday dates changed", "Daniel is now away Thu 24 – Thu 31 Dec. Cancelled Sat 2 Jan.", "/my/lessons", false ],
                 said(words(lisa, "coach_holiday_changed", holiday: christmas, data: { coach_name: "Daniel Reyes", starts_on: "2026-12-24", ends_on: "2026-12-31",
                                                                                      back_dates: [], cancelled_dates: [ "2027-01-02" ] }))
    # A parent reads whose lessons they are, and when each child's resume.
    two = [ { name: "Chloe", cancelled: [ "2026-12-26" ], resume_on: "2027-01-02" },
            { name: "Max", cancelled: [ "2026-12-24", "2026-12-26" ], resume_on: "2026-12-31" }, { name: "Lisa Moh", cancelled: [ "2026-12-27" ], resume_on: nil } ]
    assert_equal "Daniel is away Thu 24 – Sun 27 Dec. Chloe's lesson on Sat 26 Dec is cancelled. Max's lessons on Thu 24 Dec and Sat 26 Dec are cancelled. " \
                 "Your lesson on Sun 27 Dec is cancelled. Nothing is charged. Chloe's lessons resume Sat 2 Jan. Max's lessons resume Thu 31 Dec.",
                 words(lisa, "coach_holiday", holiday: christmas, data: { starts_on: "2026-12-24", ends_on: "2026-12-27", resume_on: "2026-12-31",
                                                                          skipped_dates: %w[2026-12-24 2026-12-26 2026-12-27], learners: two }).body
    assert_equal "Daniel is now away Thu 24 – Thu 31 Dec. Chloe's lesson on Sat 26 Dec is back on. Chloe's lesson on Sat 2 Jan is cancelled.",
                 words(lisa, "coach_holiday_changed", holiday: christmas,
                       data: { coach_name: "Daniel Reyes", starts_on: "2026-12-24", ends_on: "2026-12-31", back_dates: [ "2026-12-26" ], cancelled_dates: [ "2027-01-02" ],
                               learners: [ { name: "Chloe", back: [ "2026-12-26" ], cancelled: [ "2027-01-02" ] } ] }).body

    set = { starts_on: "2026-12-21", ends_on: "2026-12-27", set_by_name: "Lisa Moh", learner_names: [ "Chloe" ],
            lessons: [ { starts_at: "2026-12-26T11:00:00+08:00", learner_name: "Chloe", charged: false } ], skipped_dates: [], classes: [] }
    assert_equal [ "Holiday set", "Lisa set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec.", "/holiday/students-away?period=2026-12", false ],
                 said(words(daniel, "student_holiday_set", data: set.merge(to_coach: true)))
    assert_equal [ "Holiday set", "Tom set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec.", "/my/account/holidays", false ],
                 said(words(lisa, "student_holiday_set", data: set.merge(set_by_name: "Tom Moh")))
    assert_equal "Daniel set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec. Each lesson cancelled late comes back as credit for booked or new lessons with Daniel.",
                 words(lisa, "student_holiday_set", data: set.merge(set_by_name: "Daniel Reyes", waived: true,
                                                                   lessons: [ set[:lessons].first.merge(charged: true) ])).body
    late = set.merge(lessons: [ set[:lessons].first.merge(charged: true), { starts_at: "2026-12-27T09:00:00+08:00", learner_name: "Chloe", charged: false } ])
    assert_equal "Tom set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec and Sun 27 Dec. " \
                 "The lesson on Sat 26 Dec is a late cancellation, so it is charged.",
                 words(lisa, "student_holiday_set", data: late.merge(set_by_name: "Tom Moh")).body
    both = late.merge(lessons: late[:lessons].map { _1.merge(charged: true) }, to_coach: true)
    assert_equal "Lisa set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec and Sun 27 Dec. " \
                 "The lessons on Sat 26 Dec and Sun 27 Dec are late cancellations, so they are charged.",
                 words(daniel, "student_holiday_set", data: both).body
    free = ->(*codes) { both.merge(lessons: both[:lessons].zip(codes).map { |lesson, code| lesson.merge(free_code: code) }) }
    assert_equal "Lisa set a holiday for Chloe, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec and Sun 27 Dec. " \
                 "The lessons on Sat 26 Dec and Sun 27 Dec are late cancellations. FREE2 took off the whole price, so nothing is charged.",
                 words(daniel, "student_holiday_set", data: free.("FREE2", "FREE2")).body
    assert_match(/late cancellations\. FREE2 and TRY1 took off the whole price, so nothing is charged\.\z/,
                 words(daniel, "student_holiday_set", data: free.("FREE2", "TRY1")).body)
    assert_equal "Marcus set a holiday, Mon 21 – Sun 27 Dec. Cancelled Sat 26 Dec.",
                 words(daniel, "student_holiday_set", data: set.merge(set_by_name: "Marcus Tan", learner_names: [ "Marcus Tan" ], to_coach: true)).body

    changed = { was_starts_on: "2026-12-21", was_ends_on: "2026-12-27", starts_on: "2026-12-21", ends_on: "2027-01-03", changed_by_name: "Lisa Moh",
                learner_names: [ "Chloe" ], back_dates: [], back_classes: [], skipped_dates: [], classes: [],
                lessons: [ { starts_at: "2027-01-02T11:00:00+08:00", learner_name: "Chloe", charged: false } ] }
    assert_equal [ "Holiday dates changed", "Lisa changed Chloe's holiday to Mon 21 Dec – Sun 3 Jan. Cancelled Sat 2 Jan.", "/holiday/students-away?period=2026-12", false ],
                 said(words(daniel, "student_holiday_changed", data: changed.merge(to_coach: true)))
    assert_equal [ "Holiday dates changed", "Daniel changed Chloe's holiday to Mon 21 Dec – Sun 3 Jan. Cancelled Sat 2 Jan.", "/my/account/holidays", false ],
                 said(words(lisa, "student_holiday_changed", data: changed.merge(changed_by_name: "Daniel Reyes")))
    removed = changed.merge(starts_on: nil, ends_on: nil, back_dates: [ "2026-12-26" ], lessons: [])
    assert_equal [ "Holiday removed", "Lisa removed Chloe's holiday, Mon 21 – Sun 27 Dec. Back on Sat 26 Dec.", "/holiday/students-away?period=2026-12", false ],
                 said(words(daniel, "student_holiday_removed", data: removed.merge(to_coach: true)))
    assert_equal [ "Holiday removed", "Tom removed Chloe's holiday, Mon 21 – Sun 27 Dec. Back on Sat 26 Dec.", "/my/account/holidays", false ],
                 said(words(lisa, "student_holiday_removed", data: removed.merge(changed_by_name: "Tom Moh")))

    assert_equal [ "Tom joined as Chloe's parent", "Tom can now see, move and cancel Chloe's lessons.", "/my/account/children", false ],
                 said(words(lisa, "parent_joined", data: { learner_name: "Chloe", parent_name: "Tom Moh" }))
    assert_equal [ "Removed as a parent", "Tom removed you as a parent of Chloe. Lessons and class places you booked stay yours.", "/my/home", false ],
                 said(words(lisa, "parent_removed", data: { learner_name: "Chloe", parent_name: "Tom Moh" }))
  end

  test "a booking request says who asked for which time, and opens the coach's requests as an alarm" do
    travel_to now
    several = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    several.booking_times.create!(starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    several.booking_times.create!(starts_at: t("2026-12-20 09:00"), ends_at: t("2026-12-20 10:00"))
    one = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))

    assert_equal [ "Booking request", "Marcus asked for a lesson on Sat 19 Dec, 9:00 am.", "/schedule?show=requests", true ],
                 said(words(daniel, "booking_requested", lesson: one))
    assert_equal "Marcus asked for a lesson at one of 2 times, the first on Sat 19 Dec, 9:00 am.",
                 words(daniel, "booking_requested", lesson: several).body
    declined, expired = %w[booking_declined request_expired].map { words(marcus, _1, lesson: several, data: { starts_at: "2026-12-19T09:00:00+08:00" }) }
    assert_equal [ "Lesson not booked" ] * 2, [ declined, expired ].map(&:title)
    assert_match(/\ADaniel couldn't take your lesson at either of the 2 times asked for\. Nothing is charged\./, declined.body)
    assert_match(/\ADaniel didn't answer in time, so your lesson isn't booked at either of the 2 times asked for\. Nothing is charged\./, expired.body)
    assert_equal "Marcus asked for a lesson on Sat 19 Dec, 9:00 am instead of the skipped Sat 12 Dec lesson.",
                 words(daniel, "booking_requested", lesson: one, data: { skipped_date: "2026-12-12" }).body
  end

  # Anyone can read a locked phone, but the coach must know which of the two it is.
  test "two people with the same first name keep their whole names, another student as one who still waits" do
    lesson = lessons(:priya_request)
    said = ->(about = lesson) { words(daniel.reload, "booking_requested", lesson: about).body }
    CoachStudent.create!(coach_profile: coach_profiles(:mei), payer: marcus, learner: Learner.create!(name: "Priya Ong"), joined_on: Date.new(2026, 12, 1))
    assert_match(/\APriya asked for a lesson/, said.(), "another coach's Priya")

    ong = User.create!(email: "ong@example.sg", name: "Priya Ong", roles: [], password: "correct-horse")
    waiting = lesson.dup
    waiting.update!(learner: Learner.create!(name: "Priya Ong", user: ong), payer: ong)
    assert_match(/\APriya Lim asked for a lesson/, said.())
    assert_match(/\APriya Ong asked for a lesson/, said.(waiting))
    waiting.update!(status: "declined")
    assert_match(/\APriya asked for a lesson/, said.())

    CoachStudent.create!(coach_profile: coach, payer: ong, learner: waiting.learner, joined_on: Date.new(2026, 12, 1))
    assert_match(/\APriya Lim asked for a lesson/, said.())
  end

  test "a request for a child's lesson names the parent who asked, and whose lesson it is" do
    travel_to now
    asked = create_request(learner: :chloe, payer: lisa, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    body = -> { words(daniel, "booking_requested", lesson: asked.reload, data: { skipped_date: "2026-12-12" }).body }
    assert_equal "Lisa asked for a lesson for Chloe on Sat 19 Dec, 9:00 am instead of the skipped Sat 12 Dec lesson.", body.()

    # The other parent asked for another time for a skipped week; Lisa pays.
    series = recurring_series(:chloe_saturdays)
    asked.update!(make_up_series_id: series.id, make_up_usual_starts_at: t("2026-12-12 11:00"))
    asked.events.find_by!(kind: "made").update!(user: User.create!(email: "tom@example.sg", name: "Tom Moh", roles: []))
    assert_match "Tom asked for a lesson for Chloe on Sat 19 Dec", body.()

    assert_equal "Lisa asked for weekly lessons for Chloe, Saturdays at 11:00 am, from Sat 19 Dec.",
                 words(daniel, "series_requested", series: series, data: { starts_at: "2026-12-19T11:00:00+08:00", ends_at: "2026-12-19T12:00:00+08:00" }).body
  end

  test "a request for a group class is named as one" do
    rates = { "1" => 8000, "2" => 6000, "3" => 5000 }
    one = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    one.update!(class_rates: rates, location_name: "Kallang Tennis Centre")
    assert_equal "Marcus asked for a group class of up to 3 on Sat 19 Dec, 9:00 am.", words(daniel, "booking_requested", lesson: one).body
    declined = words(users(:marcus), "booking_declined", lesson: one)
    assert_equal [ "Class on Sat 19 Dec not booked", "Daniel couldn't take your class on Sat 19 Dec, 9:00 am. Nothing is charged. Pick another time on Daniel's booking page." ],
                 [ declined.title, declined.body ]
    assert_match(/so your class on Sat 19 Dec, 9:00 am isn't booked\./,
                 words(users(:marcus), "request_expired", lesson: one, data: { starts_at: "2026-12-19T09:00:00+08:00" }).body)

    data = { starts_at: "2026-12-16T19:00:00+08:00", ends_at: "2026-12-16T20:00:00+08:00" }
    assert_equal "Sarah asked for weekly lessons, Wednesdays at 7:00 pm, from Wed 16 Dec.", words(daniel, "series_requested", series: wednesdays, data: data).body
    wednesdays.update!(class_rates: rates)
    asked = words(daniel, "series_requested", series: wednesdays.reload, data: data)
    assert_equal [ "Weekly class request", "Sarah asked for a weekly group class of up to 3, Wednesdays at 7:00 pm, from Wed 16 Dec." ],
                 [ asked.title, asked.body ]
    declined = words(users(:sarah_koh), "series_declined", series: wednesdays, data: data)
    assert_equal [ "Weekly class not booked", "Daniel couldn't take your weekly class, Wednesdays at 7:00 pm. Nothing is charged. Pick another time on Daniel's booking page." ],
                 [ declined.title, declined.body ]
    assert_match(/so your weekly class from Wed 16 Dec isn't booked\./, words(users(:sarah_koh), "request_expired", series: wednesdays, data: data).body)
  end

  test "at night a request's first notice comes without the alarm, in its channel, unless the lesson starts within 3 hours" do
    request = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    soon = create_request(learner: :marcus, starts_at: t("2026-12-13 01:00"), ends_at: t("2026-12-13 02:00"))
    rings = ->(at, kind, lesson, data = {}) { travel_to(at) { words(daniel, kind, lesson: lesson, data: data) }.then { [ _1.alarm, _1.channel ] } }

    assert_equal [ true, "requests" ], rings.(t("2026-12-12 08:00"), "booking_requested", request)
    assert_equal [ true, "requests" ], rings.(t("2026-12-12 21:59"), "booking_requested", request)
    assert_equal [ false, "requests" ], rings.(t("2026-12-12 22:00"), "booking_requested", request)
    assert_equal [ false, "requests" ], rings.(t("2026-12-13 07:59"), "booking_requested", request)
    # The lesson starts within 3 hours: it rings.
    assert_equal [ true, "requests" ], rings.(t("2026-12-12 22:00"), "booking_requested", soon)
    assert_equal [ false, "requests" ], rings.(t("2026-12-12 22:00"), "booking_requested",
                                               create_request(learner: :marcus, starts_at: t("2026-12-13 01:01"), ends_at: t("2026-12-13 02:00")))

    # A request to move counts from the new time when it is sooner.
    lesson = chloe_lesson
    RescheduleRequest.create!(lesson: lesson, requested_by: lisa, scope: "this_lesson", status: "waiting",
                              new_starts_at: t("2026-12-13 01:30"), new_ends_at: t("2026-12-13 02:30"))
    assert_equal [ true, "requests" ],
                 rings.(t("2026-12-12 23:00"), "reschedule_requested", lesson, { starts_at: "2026-12-13T01:30:00+08:00", ends_at: "2026-12-13T02:30:00+08:00" })

    # A weather report rings at any hour, as its reminders come every 10 minutes; a no-show report has no lesson ahead.
    StudentWeatherReport.create!(lesson: lesson, reported_by: lisa, reported_at: t("2026-12-12 23:00"), status: "waiting")
    assert_equal [ true, "requests" ], rings.(t("2026-12-12 23:00"), "student_weather_reported", lesson)
    NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 23:00"), status: "waiting")
    assert_equal [ false, "requests" ], rings.(t("2026-12-12 23:00"), "no_show_reported", today)
  end

  test "at night a weekly request waits for the morning, and a lost hold rings only in the last 3 hours before the lesson" do
    series = ->(at) do
      travel_to(at) do
        words(daniel, "series_requested", series: wednesdays, data: { starts_at: "2026-12-16T19:00:00+08:00", ends_at: "2026-12-16T20:00:00+08:00" })
      end.then { [ _1.alarm, _1.channel ] }
    end
    assert_equal [ true, "requests" ], series.(t("2026-12-12 21:59"))
    assert_equal [ false, "requests" ], series.(t("2026-12-12 23:00"))

    hold = { amount_cents: 8000, coach_name: "Daniel Reyes", learner_name: "Marcus Tan" }
    lost = ->(at) { travel_to(at) { words(daniel, "lesson_hold_lost", lesson: today, data: hold) }.then { [ _1.alarm, _1.channel ] } }
    # Marcus's lesson is at 9:00 am: its last 3 hours start at 6:00 am.
    assert_equal [ false, "requests" ], lost.(t("2026-12-12 05:59"))
    assert_equal [ true, "requests" ], lost.(t("2026-12-12 06:00"))
  end

  test "while the coach has snoozed, a request's first notice comes without the alarm, on every phone, until the snooze ends" do
    request = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    coach.update!(requests_snoozed_until: t("2026-12-12 09:15"))
    rings = ->(at) { travel_to(at) { words(daniel, "booking_requested", lesson: request) }.then { [ _1.alarm, _1.channel ] } }

    assert_equal [ false, "requests" ], rings.(t("2026-12-12 09:00"))
    assert_equal [ true, "requests" ], rings.(t("2026-12-12 09:15"))

    # A weather report, which rings at any hour otherwise, is held by the snooze too.
    lesson = chloe_lesson
    StudentWeatherReport.create!(lesson: lesson, reported_by: lisa, reported_at: t("2026-12-12 09:05"), status: "waiting")
    weather = ->(at) { travel_to(at) { words(daniel, "student_weather_reported", lesson: lesson) }.alarm }
    assert_equal [ false, true ], [ weather.(t("2026-12-12 09:05")), weather.(t("2026-12-12 09:15")) ]
  end

  test "a weekly request says the day, the time and the first week" do
    travel_to now
    message = words(daniel, "series_requested", series: recurring_series(:sarah_koh_wednesdays),
                                                data: { starts_at: "2026-12-16T19:00:00+08:00", ends_at: "2026-12-16T20:00:00+08:00" })

    assert_equal [ "Weekly lesson request", "Sarah asked for weekly lessons, Wednesdays at 7:00 pm, from Wed 16 Dec.", "/schedule?show=requests", true ],
                 said(message)
  end

  test "a request to move a lesson says who asked and the new time; the coach's to the student is ordinary and opens the lesson" do
    travel_to now
    lesson = chloe_lesson
    RescheduleRequest.create!(lesson: lesson, requested_by: lisa, scope: "this_lesson", status: "waiting",
                              new_starts_at: t("2026-12-20 10:00"), new_ends_at: t("2026-12-20 11:00"))

    asked = words(daniel, "reschedule_requested", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00", ends_at: "2026-12-20T11:00:00+08:00" })
    assert_equal [ "Reschedule request", "Lisa asked to move Chloe's lesson on Sat 19 Dec, 9:00 am to Sun 20 Dec, 10:00 am.", "/schedule?show=requests", true ],
                 said(asked)

    proposed = words(lisa, "reschedule_proposed", lesson: lesson,
                                                  data: { starts_at: "2026-12-20T10:00:00+08:00", ends_at: "2026-12-20T11:00:00+08:00", scope: "all_later" })
    assert_equal [ "Daniel asked to move a lesson",
                   "Daniel asked to move Chloe's lesson on Sat 19 Dec, 9:00 am to Sun 20 Dec, 10:00 am, and every later lesson with it.",
                   "/my/lessons/#{lesson.id}", false ], said(proposed)
    several = words(lisa, "reschedule_proposed", lesson: lesson, data: { starts_at: "2026-12-20T10:00:00+08:00", times: [ {}, {}, {} ] })
    assert_equal "Daniel asked to move Chloe's lesson on Sat 19 Dec, 9:00 am to one of 3 new times.", several.body
  end

  # Grace has two children with the same coach (seen in a month's notices, 24 Dec 2026).
  test "a parent's report about a child's lesson names the child to the coach" do
    travel_to now
    lesson = chloe_lesson
    report = StudentWeatherReport.create!(lesson: lesson, reported_by: lisa, reported_at: now, status: "waiting")
    assert_match(/\ALisa asks you to cancel Chloe's lesson on Sat 19 Dec, 9:00 am for the weather\./, words(daniel, "student_weather_reported", lesson: lesson).body)
    report.update!(stopped_at: t("2026-12-19 09:20"))
    assert_match(/\ALisa reported that weather stopped play at 9:20 am in Chloe's lesson on Sat 19 Dec\./, words(daniel, "student_weather_reported", lesson: lesson).body)
  end

  test "a student's weather report says what they asked and until when the coach can answer" do
    travel_to now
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
    travel_to now
    NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 09:15"), status: "waiting")
    message = words(daniel, "no_show_reported", lesson: today)

    assert_equal [ "No-show report", "/schedule?show=requests", true ], [ message.title, message.address, message.alarm ]
    assert_equal "Marcus reported that you didn't show up for the lesson on Sat 12 Dec, 9:00 am. Answer by midnight. " \
                 "If you don't, the lesson is cancelled and you aren't paid.", message.body
  end

  # The hour's credit is Daniel's once it has expired (spec, "Packages"), and the report cancels the lesson after midnight.
  { "package" => "2026-12-12", "waiver" => "2026-12-11" }.each do |source, last_day|
    test "a no-show report for a lesson on #{source} credit whose last day is #{last_day} says truly whether the coach is paid" do
      travel_to now
      package = Package.create!(coach_profile: daniel.coach_profile, sport: today.sport, hours: 2, price_cents: 16_000, payout: "per_lesson", expiry_weeks: 4)
      purchase = PackagePurchase.create!(package: package, payer: marcus, coach_profile: daniel.coach_profile, sport: today.sport, hours: 2,
                                         price_cents: 16_000, charged_cents: 16_000, expiry_weeks: 4, payout: "per_lesson", status: "paid", paid_at: now) if source == "package"
      CreditUse.where(lesson: today).destroy_all
      batch = CreditBatch.create!(payer: marcus, coach_profile: daniel.coach_profile, sport: today.sport, source: source, minutes: 60,
                                  added_at: now, expires_on: Date.parse(last_day), package_purchase: purchase)
      today.update_columns(reserved_credit_minutes: 60)
      batch.credit_uses.create!(lesson: today, minutes: 60, status: "reserved")
      report = NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 09:15"), status: "waiting")
      unpaid = " and you aren't paid" if source == "waiver"
      assert_includes words(daniel, "no_show_reported", lesson: today).body, "If you don't, the lesson is cancelled#{unpaid}."

      travel_to report.answer_by + 1.minute
      NoShows::AcceptUnanswered.new(now: Time.current).call
      assert_includes Notification.find_by!(user: daniel, kind: "no_show_accepted").body, "is cancelled#{unpaid}."
      travel 1.hour
      Packages::Earn.expired(now: Time.current)
      assert_equal source == "package", CoachEarning.exists?(package_purchase: purchase || 0)
    end
  end

  test "a hold lost close to the lesson: the coach's alarm asks for an answer, the student gets the urgent email's words" do
    travel_to now
    data = { amount_cents: 8000, coach_name: "Daniel Reyes", learner_name: "Marcus Tan" }
    card = give_card(marcus)
    payment = CardPayment.create!(lesson: today, payer: marcus, payment_card: card, amount_cents: 8000, status: "released", intent_id: "int_lost")
    lost = LostHold.create!(lesson: today, card_payment: payment, status: "waiting")

    assert_equal [ "Payment not held", "Marcus's card can't be held for the lesson on Sat 12 Dec, 9:00 am any more. " \
                                       "Answer by Sat 12 Dec, 9:00 am. If you don't, the lesson stays on.", "/schedule?show=requests", true ],
                 said(words(daniel, "lesson_hold_lost", lesson: today, data: data))
    assert_equal [ "Fix the payment for your lesson on Sat 12 Dec",
                   "We can't hold S$80 on your card any more for your lesson with Daniel on Sat 12 Dec, 9:00 am. " \
                   "Fix it now. Until it's held, Daniel can call the lesson off.", WebAddress.url("account/pay/#{today.id}"), false ],
                 said(words(marcus, "lesson_hold_lost", lesson: today, data: data))

    lost.update!(status: "teaching", answered_by: daniel, answered_at: now)
    assert_equal "/lessons/#{today.id}", words(daniel, "lesson_hold_lost", lesson: today, data: data).address, "answered: the lesson"
  end

  test "once a request is answered, or has run out, its notice opens the lesson it was about" do
    travel_to now
    asked = create_request(learner: :marcus, starts_at: t("2026-12-19 09:00"), ends_at: t("2026-12-19 10:00"))
    asked.update!(status: "declined")
    assert_equal "/lessons/#{asked.id}", words(daniel, "booking_requested", lesson: asked).address

    lesson = chloe_lesson
    data = { starts_at: "2026-12-20T10:00:00+08:00", ends_at: "2026-12-20T11:00:00+08:00" }
    assert_equal "/lessons/#{lesson.id}", words(daniel, "reschedule_requested", lesson: lesson, data: data).address, "no request waits"

    StudentWeatherReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 08:30"), status: "closed")
    NoShowReport.create!(lesson: today, reported_by: marcus, reported_at: t("2026-12-12 09:15"), status: "accepted")
    %w[student_weather_reported no_show_reported].each do |kind|
      assert_equal "/lessons/#{today.id}", words(daniel, kind, lesson: today).address, kind
    end
  end

  test "an answered weekly request's notice opens its first lesson, or the schedule when there is none" do
    travel_to now
    series = recurring_series(:sarah_koh_wednesdays)
    address = -> { words(daniel, "series_requested", series: series.reload, data: { starts_at: "2026-12-16T19:00:00+08:00" }).address }
    assert_equal "/schedule?show=requests", address.call
    series.lessons.update_all(recurring_series_id: nil)
    series.update_columns(status: "declined")
    assert_equal "/schedule", address.call
    first = create_confirmed(learner: :marcus, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"))
    first.update_columns(recurring_series_id: series.id)
    series.update_columns(status: "active")
    assert_equal "/lessons/#{first.id}", address.call
  end

  test "a hold that failed: the student gets the urgent email's words, the coach that the lesson is cancelled" do
    data = { card_failed: true, series_ended: false }

    assert_equal [ "Your lesson on Sat 12 Dec is cancelled",
                   "Your card failed, so your lesson with Daniel on Sat 12 Dec, 9:00 am is cancelled. Nothing was charged. " \
                   "You can book it again with a new card.", WebAddress.url("account/card"), false ],
                 said(words(marcus, "lesson_hold_failed", lesson: today, data: data))
    assert_equal [ "Lesson on Sat 12 Dec is cancelled", "Marcus's payment couldn't be held, so the lesson with Marcus on Sat 12 Dec, 9:00 am is cancelled. " \
                                       "Nothing was charged.", "/lessons/#{today.id}", false ],
                 said(words(daniel, "lesson_hold_failed", lesson: today, data: data))
  end

  test "a declined renewal and one the bank must approve open the package link's screen, the email keeps the web address" do
    data = { coach_name: "Daniel Reyes", hours: 10, sport_name: "Tennis", price_cents: 76_000, link_url: "https://hicoach.app/p/K7QM4-XP2RD" }

    %w[package_renewal_declined package_renewal_needs_approval].each do |kind|
      assert_equal "/my/package-links/K7QM4-XP2RD", words(lisa, kind, data: data).address
      assert_equal "https://hicoach.app/p/K7QM4-XP2RD", Emails::Urgent.message(Notification.new(kind: kind, user: lisa, data: data.stringify_keys)).url
    end
  end

  test "a disagreement tells the other side, as an ordinary notice" do
    lesson = chloe_lesson
    open = Disagreement.create!(lesson: lesson, opened_by: lisa, side: "student", opened_at: now, reason: "Short")

    assert_equal [ "Disagreement", "Lisa disagrees about Chloe's lesson on Sat 19 Dec, 9:00 am. Send your side, then HiCoach decides.",
                   "/schedule?show=requests", false ], said(words(daniel, "lesson_disagreed", lesson: lesson, data: { by: "Lisa Moh" }))
    assert_equal [ "Disagreement", "Daniel disagrees about Chloe's lesson on Sat 19 Dec, 9:00 am. Send your side, then HiCoach decides.",
                   "/my/lessons/#{lesson.id}/disagreement", false ], said(words(lisa, "lesson_disagreed", lesson: lesson, data: { by: "Daniel Reyes" }))

    open.update!(reply: "It ran its full hour.", replied_by: daniel, replied_at: now)
    assert_equal "/lessons/#{lesson.id}", words(daniel, "lesson_disagreed", lesson: lesson, data: { by: "Lisa Moh" }).address, "answered: the lesson"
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

  test "a class place that isn't paid: the coach reads whose and of which class" do
    data = { starts_at: "2026-12-16T08:00:00+08:00", learner_name: "Chloe", payer_name: "Lisa Moh", title: "Beginners' clinic" }
    assert_equal [ "Not paid for yet", "Lisa's payment for Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am didn't go through. " \
                                       "Lisa can't book again until it's paid, and you're paid once the money arrives.", "/wallet", false ],
                 said(words(daniel, "lesson_not_paid_yet", data: data))
    # No card was tried, so none was declined: the lesson's page says the same.
    assert_equal "Lisa had no card to charge for Chloe's place in Beginners' clinic on Wed 16 Dec, 8:00 am. " \
                 "Lisa can't book again until it's paid, and you're paid once the money arrives.",
                 words(daniel, "lesson_not_paid_yet", data: data.merge(no_card: true)).body

    # Somebody who hasn't given a name yet.
    no_name = data.merge(learner_name: "New student", payer_name: "New student")
    place = "the place in Beginners' clinic on Wed 16 Dec, 8:00 am"
    assert_equal [ "The student's payment for #{place} didn't go through. The student can't book again until it's paid, and you're paid once the money arrives.",
                   "The student has paid for #{place}, so you're paid for it too.",
                   "The student hasn't paid for #{place} yet. HiCoach has paid you for it." ],
                 [ [ "lesson_not_paid_yet", {} ], [ "lesson_paid_later", {} ], [ "lesson_paid_later", { covered: true } ] ]
                   .map { |kind, more| words(daniel, kind, data: no_name.merge(more)).body }
  end

  test "weekly lessons cancelled because an account was switched off: words for the list on each side, never pushed, never whose account" do
    travel_to now
    data = { starts_at: t("2026-12-19 11:00").iso8601, weekly: true, learner_name: "Chloe", coach_name: "Daniel Reyes", lessons: [] }
    coach, family = [ daniel, lisa ].map { Notify.record(user: _1, kind: SwitchedOff::NOTICE, series: saturdays, data: data) }

    assert_equal [ "Weekly lessons cancelled", "HiCoach cancelled the weekly lessons with Chloe from Sat 19 Dec. Nothing is charged.",
                   "/schedule", false ], said(Words.new(coach).message)
    assert_equal [ "Weekly lessons cancelled", "HiCoach cancelled Chloe's weekly lessons with Daniel from Sat 19 Dec. Nothing is charged.",
                   "/my/lessons", false ], said(Words.new(family).message)
    assert_equal %w[coach student], [ coach, family ].map { Words.new(_1).side }
    assert_nil Words.for(coach)
  end

  test "the rain notice says the rain card's words and opens the lesson" do
    message = words(daniel, "rain_before_lesson", lesson: today, data: { starts_at: today.starts_at.iso8601 })

    assert_equal [ "Rain near Farrer Park Tennis Centre in the last hour", "Before your 9:00 am lesson with Marcus.",
                   "/lessons/#{today.id}", false ], said(message)
  end
end
