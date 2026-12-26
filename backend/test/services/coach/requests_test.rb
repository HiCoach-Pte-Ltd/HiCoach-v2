require "test_helper"

class Coach::RequestsTest < ActiveSupport::TestCase
  def coach = coach_profiles(:daniel)
  def requests(for_coach: coach) = Coach::Requests.new(for_coach).call[:requests]
  def entry(name) = requests.find { _1.dig(:lesson, :learner_name) == name }

  test "four requests, oldest first by when each was made" do
    assert_equal [ [ "booking", "James Wu" ], [ "series", "Sarah Koh" ], [ "booking", "Priya Lim" ], [ "reschedule", "Alex Tan" ] ],
                 requests.map { [ _1[:kind], _1.dig(:lesson, :learner_name) ] }
  end

  test "lessons asked for in one go come in the order of their times" do
    starts = [ 3, 1, 4, 2 ].map { t("2026-12-2#{_1} 07:00") }
    starts.each { |at| create_request(learner: :marcus, starts_at: at, ends_at: at + 1.hour, created_at: t("2026-12-11 10:00")) }
    assert_equal starts.sort, requests.select { _1.dig(:lesson, :learner_name) == "Marcus Tan" }.map { Time.zone.parse(_1.dig(:lesson, :starts_at)) }
  end

  test "the count matches the Home screen's" do
    assert_equal 4, Coach::Requests.waiting_count(coach)
    assert_equal 4, requests.size
  end

  # The student picks who books the court and may leave the place to agree; the coach has to know before the day.
  test "a request says no place is agreed yet, who books the court and, with several sports, which one" do
    james = lessons(:james_wu_request)
    lines = -> { entry("James Wu").values_at(:sport_line, :place_line) }
    assert_equal [ nil, nil ], lines.call
    james.update!(court_booker: "coach")
    assert_equal [ nil, "You book the court" ], lines.call
    james.update!(court_booker: "student", location_name: nil)
    assert_equal [ nil, "No place agreed yet. James books the court" ], lines.call
    # Moved from the old app without a name.
    james.payer.update!(name: LessonLinks::Create::NEW_STUDENT)
    assert_equal [ nil, "No place agreed yet. The student books the court" ], lines.call

    recurring_series(:sarah_koh_wednesdays).update!(court_booker: nil, location_name: nil)
    CoachSport.create!(coach_profile: coach, sport: Sport.create!(name: "Pickleball"), hourly_rate_cents: 6000)
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) unless coach.coach_sports.many?
    assert_equal [ "Tennis", "No place agreed yet" ], entry("Sarah Koh").values_at(:sport_line, :place_line)
    assert_equal [ nil, nil ], entry("Alex Tan").values_at(:sport_line, :place_line)
  end

  test "a time of a booking whose own deadline has passed can't be picked any more, though the coach is free then" do
    now = t("2026-12-14 08:30")
    marcus = create_request(learner: :marcus, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
    2.times { |i| marcus.booking_times.create!(starts_at: t("2026-12-14 09:00") + i.days, ends_at: t("2026-12-14 10:00") + i.days) }
    times = Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == marcus.id }[:times]
    assert_equal [ [ "Mon 14 Dec, 9:00 am", "No longer free" ], [ "Tue 15 Dec, 9:00 am", nil ] ], times.map { _1.values_at(:label, :line) }
    pick = ->(at) { Requests::AcceptBooking.new(coach, marcus, now: now, starts_at: t(at)).call }
    assert_equal "time_not_free", assert_raises(Requests::Refused) { pick.("2026-12-14 09:00") }.code
    assert_equal t("2026-12-15 09:00"), pick.("2026-12-15 09:00").lesson.starts_at
  end

  # A coach can be a student too, and a parent (one login).
  test "a request says what the coach has on then themselves, or their child, and never what the student has" do
    now = t("2026-12-12 08:45")
    mei = coach_profiles(:mei)
    line = ->(name) { Coach::Requests.new(coach).call(now: now)[:requests].find { _1.dig(:lesson, :learner_name) == name }[:outside_hours_line] }
    marcus = create_request(learner: :marcus, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
    2.times { |i| marcus.booking_times.create!(starts_at: t("2026-12-14 09:00") + i.days, ends_at: t("2026-12-14 10:00") + i.days) }
    with_mei = lambda do |learner, at, **more|
      create_confirmed(learner: :chloe, payer: coach.user, coach_profile: mei, starts_at: t(at), ends_at: t(at) + 1.hour, **more).tap { _1.update!(learner: learner) }
    end

    # Marcus himself, and a stranger's child, have a lesson with Mei then: Daniel isn't told.
    create_confirmed(learner: :marcus, coach_profile: mei, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
    create_confirmed(learner: :chloe, payer: users(:lisa), coach_profile: mei, starts_at: t("2026-12-15 09:00"), ends_at: t("2026-12-15 10:00"))
    assert_nil line.("Marcus Tan")

    own = Learner.find_by(user: coach.user) || Learner.create!(user: coach.user, name: coach.user.name)
    ben = Children.add(coach.user, name: "Ben Reyes", birth_year: 2017, now: now)
    with_mei.(own, "2026-12-14 10:00") # as his would end
    with_mei.(own, "2026-12-15 08:30", status: "waiting_for_coach")
    assert_nil line.("Marcus Tan")

    mine = with_mei.(own, "2026-12-15 09:30")
    group = GroupClass.create!(coach_profile: mei, sport: sports(:tennis), starts_at: t("2026-12-14 08:30"), ends_at: t("2026-12-14 09:30"),
                               location_name: "Mei's court", capacity: 4, min_students: 2, rates: { "2" => 6000, "3" => 5000, "4" => 5500 })
    group.places.create!(learner: ben, payer: coach.user, status: "confirmed")
    # In a later week of a weekly request too.
    with_mei.(own, "2026-12-23 19:30")
    assert_equal [ "Your child Ben has a class with Mei on Mon 14 Dec, 8:30 am. You have a lesson with Mei on Tue 15 Dec, 9:30 am.",
                   "You have a lesson with Mei on Wed 23 Dec, 7:30 pm." ], [ "Marcus Tan", "Sarah Koh" ].map(&line)

    CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t("2026-12-15 09:00"), ends_at: t("2026-12-15 09:30"))
    assert_equal "Your child Ben has a class with Mei on Mon 14 Dec, 8:30 am. You have a lesson with Mei on Tue 15 Dec, 9:30 am. " \
                 "Your Google Calendar is busy on Tue 15 Dec, 9:00 am.", line.("Marcus Tan")

    # It stops nothing.
    assert_equal "confirmed", Requests::AcceptBooking.new(coach, marcus, now: now, starts_at: t("2026-12-15 09:00")).call.lesson.status
    assert_equal "confirmed", mine.reload.status
  end

  test "a request says when the coach's calendar has become busy then, and accepting still works" do
    now = t("2026-12-12 08:45")
    line = ->(name) { Coach::Requests.new(coach).call(now: now)[:requests].find { _1.dig(:lesson, :learner_name) == name }[:outside_hours_line] }
    busy = ->(from, to) { CalendarBusyBlock.create!(calendar_connection: calendar_connections(:daniel), starts_at: t(from), ends_at: t(to)) }
    marcus = create_request(learner: :marcus, starts_at: t("2026-12-14 09:00"), ends_at: t("2026-12-14 10:00"))
    2.times { |i| marcus.booking_times.create!(starts_at: t("2026-12-14 09:00") + i.days, ends_at: t("2026-12-14 10:00") + i.days) }
    create_request(learner: :nina, starts_at: t("2026-12-17 23:00"), ends_at: t("2026-12-18 00:00"))
    assert_equal [ nil, nil, nil, "Outside your weekly hours" ], [ "Alex Tan", "Marcus Tan", "Sarah Koh", "Nina Park" ].map(&line)

    # Ending as the time starts isn't busy then.
    busy.("2026-12-13 06:00", "2026-12-13 07:00")
    assert_nil line.("Alex Tan")
    busy.("2026-12-13 07:30", "2026-12-13 09:00")
    busy.("2026-12-15 09:00", "2026-12-15 09:30")
    busy.("2026-12-23 19:30", "2026-12-23 20:30")
    busy.("2027-01-06 18:00", "2027-01-06 22:00")
    busy.("2026-12-17 22:00", "2026-12-18 02:00")
    assert_equal [ "Your Google Calendar is busy then.", "Your Google Calendar is busy on Tue 15 Dec, 9:00 am.",
                   "Your Google Calendar is busy on Wed 23 Dec and Wed 6 Jan.", "Outside your weekly hours. Your Google Calendar is busy then." ],
                 [ "Alex Tan", "Marcus Tan", "Sarah Koh", "Nina Park" ].map(&line)

    # A week with no lesson can't clash.
    SeriesWeek.create!(recurring_series: recurring_series(:sarah_koh_wednesdays), usual_starts_at: t("2027-01-06 19:00"), status: "skipped", reason: "coach_choice")
    assert_equal "Your Google Calendar is busy on Wed 23 Dec.", line.("Sarah Koh")

    Reschedules::Answer.new(reschedule_requests(:alex_moves_sunday), by: coach.user, accept: true, now: now).call
    assert_equal t("2026-12-13 07:00"), lessons(:alex_next_sunday).reload.starts_at
  end

  test "two requests for the same time each name the other" do
    assert_equal [ "Priya Lim" ], entry("James Wu")[:also_requested_by]
    assert_equal [ "James Wu" ], entry("Priya Lim")[:also_requested_by]
  end

  test "requests for the same time form one stack, named by the oldest of them" do
    james, priya = entry("James Wu")[:same_time], entry("Priya Lim")[:same_time]
    assert_equal lessons(:james_wu_request).id, james[:id]
    assert_equal james[:id], priya[:id]
    assert_nil entry("Sarah Koh")[:same_time]
    assert_nil entry("Alex Tan")[:same_time]
  end

  test "a request that competes with one of the stack through another joins the same stack" do
    lessons(:priya_request).update!(starts_at: t("2026-12-15 18:30"), ends_at: t("2026-12-15 19:30"))
    create_request(learner: :marcus, starts_at: t("2026-12-15 19:15"), ends_at: t("2026-12-15 20:15"), created_at: t("2026-12-11 10:00"))
    assert_equal [ "Priya Lim" ], entry("Marcus Tan")[:also_requested_by], "Marcus overlaps Priya only"
    assert_equal [ entry("James Wu")[:same_time][:id] ] * 3,
                 [ "James Wu", "Priya Lim", "Marcus Tan" ].map { entry(_1)[:same_time][:id] }
  end

  test "each card in a stack says how long the student has had lessons with the coach" do
    assert_equal "New student", entry("James Wu")[:same_time][:history_line]
    assert_equal "4 lessons with you since Dec 2026", entry("Priya Lim")[:same_time][:history_line]
  end

  test "each card compares what the coach earns with the highest-earning other request" do
    lessons(:priya_request).update!(rate_cents: 7000)
    assert_equal "S$9.64 more than Priya", entry("James Wu")[:same_time][:compare_line]
    assert_equal "S$9.64 less than James", entry("Priya Lim")[:same_time][:compare_line]
    create_request(learner: :marcus, starts_at: t("2026-12-15 18:00"), ends_at: t("2026-12-15 19:00"), rate_cents: 9000)
    assert_equal "S$9.64 less than Marcus", entry("James Wu")[:same_time][:compare_line], "against the one earning most"
    assert_equal "S$9.64 more than James", entry("Marcus Tan")[:same_time][:compare_line]
  end

  test "two requests earning the same say so" do
    assert_equal "Earns the same as Priya", entry("James Wu")[:same_time][:compare_line]
  end

  test "a request paid with credit and one paid by card say how each pays; one paid with both is not compared" do
    lines = -> { [ "James Wu", "Priya Lim" ].map { entry(_1)[:same_time][:compare_line] } }
    lessons(:priya_request).update!(reserved_credit_minutes: 60)
    assert_equal [ "Pays by card; Priya pays with credit", "Paid with credit; James pays by card" ], lines.call
    lessons(:priya_request).update!(reserved_credit_minutes: 30)
    assert_equal [ nil, nil ], lines.call
    assert_equal "Paid with 30 min of credit, then by card", entry("Priya Lim").dig(:lesson, :credit, :line)
  end

  test "accepting from a stack asks first until the coach says not to" do
    assert entry("James Wu")[:same_time][:confirm]
    coach.update!(confirm_same_time_accept: false)
    assert_not entry("James Wu")[:same_time][:confirm]
  end

  test "requests that merely touch do not overlap" do
    lessons(:priya_request).update!(starts_at: t("2026-12-15 19:00"), ends_at: t("2026-12-15 20:00"))
    assert_equal [], entry("James Wu")[:also_requested_by]
    lessons(:priya_request).update!(starts_at: t("2026-12-15 18:59"), ends_at: t("2026-12-15 19:59"))
    assert_equal [ "Priya Lim" ], entry("James Wu")[:also_requested_by]
  end

  test "requests that overlap by less than a minute do not compete" do
    lessons(:priya_request).update!(starts_at: t("2026-12-15 19:00") - 30, ends_at: t("2026-12-15 20:00"))
    assert_equal [], entry("James Wu")[:also_requested_by]
  end

  def now = t("2026-12-12 08:45")

  # Lisa reports weather on Chloe's lesson today, 11:00 am to 12:00 pm.
  def lisa_reports_weather(stopped_at: t("2026-12-12 11:20"), at: t("2026-12-12 11:25"))
    Weather::StudentReport.new(users(:lisa), lessons(:chloe_today), stopped_at: stopped_at, now: at).call
  end

  def weather_reports(for_coach: coach) = Coach::Requests.new(for_coach).call(now: t("2026-12-12 11:30"))[:weather_reports]

  test "a student's weather report is listed on its own, and counted" do
    assert_equal [], weather_reports
    report = lisa_reports_weather
    entry = weather_reports.sole
    assert_equal [ report.id, lessons(:chloe_today).id, "Chloe", "Lisa Moh" ],
                 [ entry[:id], *entry[:lesson].values_at(:id, :learner_name, :payer_name) ]
    assert_equal "Lisa reported that weather stopped play at 11:20 am: 30 min played. If you agree, Lisa gets 30 min of credit back. Your earnings for this lesson don't change.", entry[:line]
    assert_equal [ "2026-12-12T13:00:00+08:00", "Answer by 1:00 pm. If you don't, it is accepted." ], entry.values_at(:answer_by, :answer_by_line)
    assert_equal 5, Coach::Requests.waiting_count(coach)
    assert_equal 4, requests.size, "the other requests stay as they were"
    assert_equal [], weather_reports(for_coach: coach_profiles(:mei))
  end

  test "a report from before the start says, once the lesson is on, that agreeing doesn't change the earnings" do
    lisa_reports_weather(stopped_at: nil, at: t("2026-12-12 10:30"))
    assert_equal "Lisa asked before the lesson to cancel it for the weather. If you agree, none of it counts as played, and Lisa gets 1 h of credit back. " \
                 "Your earnings for this lesson don't change.", weather_reports.sole[:line]
  end

  test "an answer due after midnight, or on another day than the report, says the day" do
    lesson = lessons(:chloe_today)
    lesson.update!(starts_at: t("2026-12-12 22:30"), ends_at: t("2026-12-12 23:30"))
    lisa_reports_weather(stopped_at: nil, at: t("2026-12-12 22:00"))
    assert_equal "Answer by Sun 13 Dec, 12:30 am. If you don't, it is accepted.", weather_reports.sole[:answer_by_line]
    lesson.update!(ends_at: t("2026-12-12 22:59"))
    assert_equal "Answer by 11:59 pm. If you don't, it is accepted.", weather_reports.sole[:answer_by_line]
  end

  test "it is still listed once the lesson has ended, and gone when answered" do
    lisa_reports_weather
    lessons(:chloe_today).reload.update!(status: "completed")
    assert_equal 1, weather_reports.size
    Weather::AnswerStudentReport.new(lessons(:chloe_today), agree: false, now: t("2026-12-12 12:10"), by: users(:daniel)).call
    assert_equal [], weather_reports
    assert_equal 4, Coach::Requests.waiting_count(coach)
  end

  test "a report that the coach didn't show up is listed on its own, and counted" do
    report = NoShows::Report.new(users(:lisa), lessons(:chloe_today), now: t("2026-12-12 11:12")).call
    entry = Coach::Requests.new(coach).call(now: t("2026-12-12 11:30"))[:no_show_reports].sole
    assert_equal [ report.id, lessons(:chloe_today).id, "Chloe" ], [ entry[:id], *entry[:lesson].values_at(:id, :learner_name) ]
    assert_equal "Lisa reported at 11:12 am that you didn't show up. If you agree, the lesson is cancelled and Lisa isn't charged. " \
                 "You get no penalty point.", entry[:line]
    assert_equal [ "2026-12-13T00:00:00+08:00", "Answer by midnight. If you don't, the lesson is cancelled and you aren't paid." ],
                 entry.values_at(:answer_by, :answer_by_line)
    assert_equal [], weather_reports
    assert_equal 5, Coach::Requests.waiting_count(coach)
    NoShows::TakeBack.new(lessons(:chloe_today), by: users(:lisa), now: t("2026-12-12 11:14")).call
    assert_equal 4, Coach::Requests.waiting_count(coach)
  end

  test "a student's disagreement waits for Daniel's side, and is counted until he sends it" do
    lesson = lessons(:chloe_today)
    write = lambda do |side, user, text|
      travel_to(t("2026-12-12 12:30")) { Disagreements::Write.new(lesson, user: user, side: side, text: text, now: Time.current).call }
    end
    disagreement = write.("student", users(:lisa), "Daniel left at 11:30.")
    entry = Coach::Requests.new(coach).call(now: t("2026-12-12 12:40"))[:disagreements].sole
    assert_equal [ disagreement.id, lesson.id ], [ entry[:id], entry[:lesson][:id] ]
    assert_equal [ "Lisa disagrees about this lesson. Send your side, then HiCoach decides.", "Daniel left at 11:30." ],
                 entry.values_at(:line, :text)
    assert_equal 5, Coach::Requests.waiting_count(coach)
    write.("coach", users(:daniel), "We finished at 12.")
    assert_empty Coach::Requests.new(coach).call(now: t("2026-12-12 12:40"))[:disagreements]
    assert_equal 4, Coach::Requests.waiting_count(coach)
  end

  test "it isn't listed once the lesson was cancelled another way" do
    lisa_reports_weather(stopped_at: nil, at: t("2026-12-12 10:00"))
    Lessons::CancelByCoach.new(coach, lessons(:chloe_today), reason: "other", scope: "this_lesson", now: t("2026-12-12 10:05")).call
    assert_equal [], weather_reports
    details = Coach::LessonDetails.new(coach, lessons(:chloe_today).reload, now: t("2026-12-12 10:06")).call
    assert_nil details[:student_weather]
    assert_not_includes details[:actions], "agree_weather"
  end

  # Lisa asks to move Chloe's lessons from Sat 19 Dec to Sundays 9:00 am.
  def lisa_change(scope: "all_later", until_on: nil)
    RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:lisa), scope: scope, until_on: until_on,
                              new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"), created_at: now)
  end

  def marcus_sundays_request
    RecurringSeries.create!(coach_profile: coach, sport: sports(:tennis), learner: learners(:marcus), payer: learners(:marcus).user,
                            weekday: 7, start_minute: 9 * 60, duration_minutes: 60, starts_on: Date.new(2027, 2, 7),
                            location_name: "Condo court, Tampines", status: "waiting_for_coach", rate_cents: 8000, created_at: now)
  end

  test "a student's series change says what it changes (review 3)" do
    lisa_change
    assert_equal({ scope: "all_later", until_on: nil, line: "From Sun 20 Dec, every Sun at 9:00 am." }, entry("Chloe")[:change])
    assert_nil entry("James Wu")[:change]
    assert_nil entry("Alex Tan")[:change]   # this lesson only
    lessons(:chloe_dec_19).reschedule_requests.delete_all
    lisa_change(scope: "until", until_on: Date.new(2027, 1, 2))
    assert_equal({ scope: "until", until_on: "2027-01-02", line: "From Sat 19 Dec until Sat 2 Jan. After that, back to Saturdays at 11:00 am." },
                 entry("Chloe")[:change])
  end

  test "a student's series change names the weeks it skips" do
    lisa_change.reschedule_request_weeks.create!(usual_starts_at: t("2027-01-02 11:00"), choice: "skip")
    assert_equal "From Sun 20 Dec, every Sun at 9:00 am. Skipped: Sat 2 Jan.", entry("Chloe")[:change][:line]
  end

  test "a request to move says who asked: either parent, not always the one who pays" do
    GuardianLink.create!(parent: users(:marcus), learner: learners(:chloe))
    lisa_change.update!(requested_by: users(:marcus))
    assert_equal "Marcus", entry("Chloe")[:asked_by]
    assert_nil entry("James Wu")[:asked_by]   # a booking
  end

  test "a student's series change competes with a series request week by week; with a one-off booking at its first time only" do
    lisa_change
    marcus_sundays_request
    assert_equal [ "Marcus Tan" ], entry("Chloe")[:also_requested_by]
    assert_includes entry("Marcus Tan")[:also_requested_by], "Chloe"
    create_request(learner: :priya, starts_at: t("2027-01-03 09:00"), ends_at: t("2027-01-03 10:00"))   # a later week
    assert_equal [ "Marcus Tan" ], entry("Chloe")[:also_requested_by]
    create_request(learner: :alex, starts_at: t("2026-12-20 09:30"), ends_at: t("2026-12-20 10:30"))   # its first new time
    assert_equal [ "Marcus Tan", "Alex Tan" ].sort, entry("Chloe")[:also_requested_by].sort
  end

  test "a series change for a period that ends before the series request starts doesn't compete with it" do
    lisa_change(scope: "until", until_on: Date.new(2027, 1, 30))
    marcus_sundays_request
    assert_equal [], entry("Chloe")[:also_requested_by]
  end

  test "a reschedule request counts at its proposed new time" do
    lessons(:priya_request).update!(starts_at: t("2026-12-13 07:30"), ends_at: t("2026-12-13 08:30"))
    assert_equal [ "Priya Lim" ], entry("Alex Tan")[:also_requested_by]
    assert_equal [ "Alex Tan" ], entry("Priya Lim")[:also_requested_by]
  end

  test "each entry carries the id to answer it by: the lesson, the series or the reschedule request" do
    assert_equal [ lessons(:james_wu_request).id, recurring_series(:sarah_koh_wednesdays).id,
                   lessons(:priya_request).id, reschedule_requests(:alex_moves_sunday).id ], requests.map { _1[:id] }
  end

  test "a series request competes with a request for its time in any week, not only the first" do
    create_request(learner: :marcus, starts_at: t("2027-02-03 19:30"), ends_at: t("2027-02-03 20:30"))
    assert_equal [ "Marcus Tan" ], entry("Sarah Koh")[:also_requested_by]
    assert_equal [ "Sarah Koh" ], entry("Marcus Tan")[:also_requested_by]
  end

  test "two series requests compete in a later week even when neither's first time meets the other" do
    SeriesWeek.create!(recurring_series: recurring_series(:sarah_koh_wednesdays), usual_starts_at: t("2026-12-23 19:00"),
                       status: "skipped", reason: "holiday")
    recurring_series(:sarah_koh_wednesdays).dup.tap do
      _1.update!(learner: learners(:marcus), payer: users(:marcus), starts_on: Date.new(2026, 12, 23), start_minute: 19 * 60 + 30)
    end
    assert_equal [ "Marcus Tan" ], entry("Sarah Koh")[:also_requested_by]
    assert_equal [ "Sarah Koh" ], entry("Marcus Tan")[:also_requested_by]
  end

  test "two series requests on different days do not compete" do
    recurring_series(:sarah_koh_wednesdays).dup.tap do
      _1.update!(learner: learners(:marcus), payer: users(:marcus), weekday: 4, starts_on: Date.new(2026, 12, 17))
    end
    assert_equal [], entry("Sarah Koh")[:also_requested_by]
  end

  test "a request before the series request starts does not compete with it" do
    create_request(learner: :marcus, starts_at: t("2026-12-09 19:00"), ends_at: t("2026-12-09 20:00"))
    assert_equal [], entry("Sarah Koh")[:also_requested_by]
  end

  test "the coach's own reschedule proposal is not a request waiting for the coach" do
    RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:daniel), scope: "this_lesson",
                              new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
    assert_equal 4, Coach::Requests.waiting_count(coach)
    assert_equal 4, requests.size
    assert_equal 2, Coach::Requests.waiting_reschedules_all_sides(coach).count
  end

  test "another coach's request for the same hour is not named" do
    assert_not_includes entry("James Wu")[:also_requested_by], "Nina Park"
  end

  test "a booking entry carries the lesson card, note, photo and no series" do
    james = entry("James Wu")
    assert_equal Coach::LessonCard.call(lessons(:james_wu_request), money: true), james[:lesson]
    assert_equal "You earn S$76.12", james.dig(:lesson, :money, :line)
    assert_equal "waiting_for_coach", james.dig(:lesson, :status)
    assert_equal "First lesson. I'd like to work on my serve.", james[:student_note]
    assert_equal "https://hicoach.app/assets/img/people/james-wu.webp", james[:learner_photo_url]
    assert_nil james[:series]
    assert_nil entry("Priya Lim")[:learner_photo_url]
    assert_nil entry("Priya Lim")[:student_note]
  end

  test "a series request is the series' first occurrence as a lesson card" do
    sarah = entry("Sarah Koh")
    series = recurring_series(:sarah_koh_wednesdays)
    assert_equal({ id: series.id, starts_at: "2026-12-16T19:00:00+08:00", ends_at: "2026-12-16T20:00:00+08:00",
                   learner_name: "Sarah Koh", learner_age: nil, payer_name: nil, location_name: "Condo court, Tiong Bahru", place_line: "Condo court, Tiong Bahru",
                   private_note: nil, private_note_from: nil, status: "waiting_for_coach", late_cancellation: false, expired: false, new_student_title: nil, weather_stopped: false,
                   rain: nil, money: { line: "You earn S$76.12 per lesson paid by card", card_cents: 8000, coach_receives_cents: 7612 },
                   credit: nil, card_missing: false, series: { weekday: 3, starts_on: "2026-12-16" }, reschedule: nil },
                 sarah[:lesson])
    assert_equal({ weekday: 3, starts_on: "2026-12-16" }, sarah[:series])
    assert_equal "Looking for a regular evening slot.", sarah[:student_note]
    assert_equal "series", sarah[:kind]
  end

  test "a series request says what each lesson earns, as the lessons it makes then do" do
    series = recurring_series(:sarah_koh_wednesdays)
    series.update!(duration_minutes: 90, surcharge_cents: 2000)
    travel_to t("2026-12-12 08:45") do
      money = entry("Sarah Koh").dig(:lesson, :money)
      # S$120 and S$20 distance: S$140 less 3.6% (S$5.04) and S$1.
      assert_equal({ line: "You earn S$133.96 per lesson paid by card", card_cents: 14_000, coach_receives_cents: 13_396 }, money)
      lessons = Requests::AcceptSeries.new(coach, series, now: Time.current).call.lessons
      assert_equal [ 13_396 ], lessons.map { Coach::LessonMoney.for(_1)[:coach_receives_cents] }.uniq
    end
  end

  test "a series request with a promo code: the coach's own is named, HiCoach's leaves what the coach earns" do
    series = recurring_series(:sarah_koh_wednesdays)
    line = -> { entry("Sarah Koh").dig(:lesson, :money, :line) }
    series.update!(promo_code: PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50))
    assert_equal "You earn S$76.12 per lesson paid by card, before your code SUMMER10", line.call
    series.update!(promo_code: PromoCode.create!(code: "HELLO", percent_off: 50))
    assert_equal "You earn S$76.12 per lesson paid by card", line.call
  end

  test "a series request in a stack is still not compared by what it earns" do
    create_request(learner: :marcus, starts_at: t("2026-12-16 19:00"), ends_at: t("2026-12-16 20:00"))
    assert_equal [ nil, nil ], [ "Sarah Koh", "Marcus Tan" ].map { entry(_1)[:same_time][:compare_line] }
  end

  test "a series request has the same keys as every other lesson card" do
    assert_equal Coach::LessonCard.call(lessons(:james_wu_request)).keys, entry("Sarah Koh")[:lesson].keys
  end

  test "a reschedule entry is the booked lesson with its reschedule filled, and the student's note" do
    alex = entry("Alex Tan")
    assert_equal "reschedule", alex[:kind]
    assert_equal lessons(:alex_next_sunday).id, alex.dig(:lesson, :id)
    assert_equal "confirmed", alex.dig(:lesson, :status)
    assert_equal "2026-12-13T10:00:00+08:00", alex.dig(:lesson, :starts_at)
    assert_equal({ new_starts_at: "2026-12-13T07:00:00+08:00", new_ends_at: "2026-12-13T08:00:00+08:00", requested_by: "student" },
                 alex.dig(:lesson, :reschedule))
    assert_equal "Family lunch came up, sorry.", alex[:student_note]
    assert_nil alex[:series]
  end

  test "answered requests are not listed" do
    reschedule_requests(:alex_moves_sunday).update!(status: "accepted")
    recurring_series(:sarah_koh_wednesdays).update!(status: "active")
    lessons(:james_wu_request).update!(status: "confirmed")
    assert_equal [ "Priya Lim" ], requests.map { _1.dig(:lesson, :learner_name) }
  end

  test "a waiting lesson that belongs to a series request is not listed as a booking" do
    lessons(:priya_request).update!(recurring_series: recurring_series(:sarah_koh_wednesdays),
                                    series_usual_starts_at: lessons(:priya_request).starts_at)
    assert_equal %w[booking series reschedule], requests.map { _1[:kind] }
    assert_equal requests.size, Coach::Requests.waiting_count(coach)
  end

  test "another coach's requests never appear" do
    assert_not_includes requests.map { _1.dig(:lesson, :learner_name) }, "Nina Park"
    assert_equal [ "Nina Park" ], requests(for_coach: coach_profiles(:mei)).map { _1.dig(:lesson, :learner_name) }
  end

  test "listing requests does not query once per request" do
    Fees.find(Fees.first.id)   # read once for the process: read here, whichever test runs first
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { requests }
    # 19: one more since a booking can offer several times (BookingTime, read once for all).
    # 21 with students' weather reports and no-show reports: one more query each for the whole list.
    # 22 with lost card holds: one more. 23 with students' disagreements: one more.
    # 24 with classes cancelled late: one more. 26 with whether weather stopped each lesson: one more
    # for the bookings and one for the reschedule requests. 27 with "Outside your weekly hours": the
    # weekly hours, read once for all the bookings. 28 with the lessons taught to students in a
    # same-time stack: one more for the whole list. 29 with the fee the lessons were booked at: read
    # once for the process (Fees.find). 30 with students' no-show reports about group classes: one more.
    # 32 with the times the coach's calendar is busy: the coach's login and those times, read once.
    # 33 with whether the coach teaches several sports, asked once.
    # 35 with who asked to move a lesson and the weeks a change skips: one query each for the whole list.
    # 36 with what the coach has on themselves then: the coach's own learner and children, read once.
    # 37 with students' weather reports about group classes: one more for the whole list.
    assert_operator count, :<=, 37
  end

  test "another series request adds no query" do
    count_queries = lambda do
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
      # Without the query cache: which reads it answers depends on the order the rows happen to come in.
      ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { requests } }
      count
    end
    before = count_queries.call
    recurring_series(:sarah_koh_wednesdays).dup.tap { _1.update!(learner: learners(:marcus), payer: users(:marcus), weekday: 4, starts_on: Date.new(2026, 12, 17)) }
    assert_operator count_queries.call, :<=, before
  end
end
