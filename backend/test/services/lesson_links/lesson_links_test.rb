require "test_helper"

# Lesson links (spec, "Payment links", "New students" and "Lesson links and Invite: answers of 7 Dec
# 2026"): checking a time, sending a link, and how a link closes.
module LessonLinks
  class LessonLinksTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)

    setup do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
      CoachStudent.create!(coach_profile: coach, payer: users(:marcus), learner: learners(:marcus), joined_on: Date.new(2026, 9, 1))
    end

    def params(**overrides)
      ActionController::Parameters.new({
        student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student",
        title: "Chloe's serve", note_for_student: "Chloe brings her own racquet.", private_note: "Unit #12-04"
      }.merge(overrides))
    end

    def check(**overrides) = Check.for_params(coach, params(**overrides), now: now)
    def create(**overrides) = Create.new(coach, params(**overrides), now: now).call

    def refusal_code
      yield
      nil
    rescue Requests::Refused => e
      e.code
    end

    test "a free time inside the coach's hours: no refusal, no warnings, the price" do
      assert_equal({ refusal: nil, warnings: [], price: "S$80", price_line: "No distance charge.", price_line_opens: nil,
                     hourly_rate_cents: 8000, usual_hourly_rate_cents: 8000, ends_on: nil }, check)
    end

    test "outside the weekly hours, or busy in Google Calendar, only warns" do
      assert_equal [ "Outside your weekly hours." ], check(starts_at: "2026-12-18T09:00:00+08:00")[:warnings]
      busy = check(starts_at: "2026-12-15T19:00:00+08:00")
      assert_nil busy[:refusal]
      assert_equal [ "Your Google Calendar is busy then." ], busy[:warnings]
    end

    test "a confirmed lesson, a held series week or a holiday stops the link" do
      assert_equal "time_taken", check(starts_at: "2026-12-12T09:00:00+08:00")[:refusal][:code]
      held = check(starts_at: "2027-01-04T19:00:00+08:00")[:refusal]
      assert_equal "held_by_series", held[:code]
      assert_equal "Ravi Nair's Monday series holds this time. Move or cancel that week's lesson first.", held[:message]
      assert_equal "on_holiday", check(starts_at: "2026-12-24T09:00:00+08:00")[:refusal][:code]
    end

    # A 90-minute class every Wednesday at 8:00 am.
    def weekly_class(**overrides)
      form = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 90, repeats: true, location_name: "Kallang Tennis Centre",
               capacity: 2, min_students: 2, title: "Beginners' clinic", rates: [ { students: 2, hourly_rate_cents: 6000 } ] }
      GroupClasses::Create.new(coach, ActionController::Parameters.new(form.merge(overrides)), now: now).call
    end

    test "a weekly lesson can't be set where a weekly class is, in any week: refused, naming the class" do
      weekly_class
      held = check(starts_at: "2026-12-23T09:00:00+08:00", repeats: true)[:refusal]   # shares 9:00 to 9:30 am
      assert_equal [ "held_by_class", "Your weekly class Beginners' clinic has this time every Wednesday. Another weekly lesson or class can't take it." ], held.values_at(:code, :message)
      assert_no_difference -> { LessonLink.count } do
        assert_equal "held_by_class", refusal_code { create(starts_at: "2026-12-23T09:00:00+08:00", repeats: true) }
      end
      assert_equal "time_taken", check(starts_at: "2026-12-23T09:00:00+08:00")[:refusal][:code]   # one lesson there: just taken
    end

    test "a weekly lesson before a weekly class that starts later runs until the week before it, and says so" do
      weekly_class(starts_at: "2027-03-10T08:00:00+08:00", ends_on: "2027-03-31")
      result = check(repeats: true)   # Wednesdays 8:00 am from 16 Dec meet it on 10 Mar
      assert_equal [ nil, "2027-03-03" ], result.values_at(:refusal, :ends_on)
      assert_equal [ "This weekly lesson runs from Wed 16 Dec to Wed 3 Mar, 12 lessons. It stops there because your weekly class "                      "Beginners' clinic has this time from Wed 10 Mar." ], result[:warnings]

      link = create(repeats: true)
      assert_equal Date.new(2027, 3, 3), link.recurring_series.ends_on
      assert_includes Share.call(link)[:message], "Wednesdays at 8:00 am from Wed 16 Dec to Wed 3 Mar, 12 lessons, at Condo court, East Coast."
      page = Page.new(link, users(:lisa), now: now)
      assert_equal "Wednesdays at 8:00 am, from Wed 16 Dec to Wed 3 Mar, 12 lessons", page.when_line
      assert_equal "It stops there because Daniel's weekly class Beginners' clinic has this time from Wed 10 Mar.", page.ends_line
    end

    test "with fewer than two weeks before the class it is refused; once the class has ended its time is free" do
      weekly_class(starts_at: "2027-03-10T08:00:00+08:00", ends_on: "2027-03-31")
      assert_equal "held_by_class", check(starts_at: "2027-03-03T08:00:00+08:00", repeats: true)[:refusal][:code]
      after = check(starts_at: "2027-04-07T08:00:00+08:00", repeats: true)
      assert_equal [ nil, nil ], after.values_at(:refusal, :ends_on)
    end

    test "a series: a later week that is taken, or in the coach's own holiday, is skipped, and says which" do
      result = check(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      assert_nil result[:refusal]
      assert_equal [ "Outside your weekly hours.", "You're on holiday on Thu 24 Dec, so that week is skipped." ], result[:warnings]

      create_confirmed(learner: :marcus, starts_at: t("2026-12-23 09:00"), ends_at: t("2026-12-23 10:00"))
      assert_equal [ "Wed 23 Dec is taken, so that week is skipped." ], check(starts_at: "2026-12-16T09:00:00+08:00", repeats: true)[:warnings]
    end

    test "what the form refuses" do
      assert_equal "link_length", refusal_code { check(duration_minutes: 45) }
      assert_equal "link_time", refusal_code { check(starts_at: "2026-12-12T08:00:00+08:00") }
      assert_equal "link_time", refusal_code { check(starts_at: "2026-12-16T08:15:00+08:00") }
      assert_equal "link_student", refusal_code { create(student: { learner_id: learners(:alex).id, payer_id: users(:alex).id }) }
      assert_equal "link_place", refusal_code { create(location_name: "") }
      assert_equal "link_court", refusal_code { create(court_booker: nil) }
      assert_equal "time_taken", refusal_code { create(starts_at: "2026-12-12T09:00:00+08:00") }
    end

    test "a link for Lisa's Chloe: the lesson waits for the student, and the message is ready" do
      link = create
      lesson = link.lesson
      assert_equal %w[waiting_for_student payment_link], [ lesson.status, lesson.created_via ]
      assert_equal [ learners(:chloe), users(:lisa) ], [ lesson.learner, lesson.payer ]
      assert_equal [ t("2026-12-16 08:00"), t("2026-12-16 09:00"), 8000 ], [ lesson.starts_at, lesson.ends_at, lesson.rate_cents ]
      assert_equal [ "Chloe's serve", "Chloe brings her own racquet.", "Unit #12-04", "student" ],
                   [ lesson.title, lesson.coach_note_for_student, lesson.coach_private_note, lesson.court_booker ]
      assert link.for_child
      assert_match(/\A[0-9A-HJKMNP-TV-Z]{10}\z/, link.code)

      share = Share.call(link)
      assert_equal "hicoach.app/l/#{link.display_code}", share[:shown]
      assert_equal "Chloe's serve with Daniel Reyes", share[:heading]
      assert_equal "Hi Lisa, here's Chloe's next lesson with me: Wed 16 Dec, 8:00 am at Condo court, East Coast. " \
                   "Check the details and accept here: hicoach.app/l/#{link.display_code}", share[:message]
    end

    test "the message names the court the coach typed, for a lesson and a weekly one, and never what a student typed" do
      link = create
      link.lesson.update!(location_name: "Kallang Tennis Centre", location_detail: "Court 3")
      assert_includes Share.call(link)[:message], "Wed 16 Dec, 8:00 am at Kallang Tennis Centre · Court 3. Check the details"
      link.update!(place_chosen_by: "student")
      assert_includes Share.call(link)[:message], "Wed 16 Dec, 8:00 am at Kallang Tennis Centre. Check the details"

      weekly = create(starts_at: "2026-12-17T08:00:00+08:00", repeats: true)
      weekly.first_lesson.update!(location_name: "Kallang Tennis Centre", location_detail: "Court 3")
      assert_includes Share.call(weekly)[:message], "at Kallang Tennis Centre · Court 3. Check the details"
    end

    test "the message names the court the coach typed, for a lesson and a weekly one, and never what a student typed" do
      link = create
      link.lesson.update!(location_name: "Kallang Tennis Centre", location_detail: "Court 3")
      assert_includes Share.call(link)[:message], "Wed 16 Dec, 8:00 am at Kallang Tennis Centre · Court 3. Check the details"
      link.update!(place_chosen_by: "student")
      assert_includes Share.call(link)[:message], "Wed 16 Dec, 8:00 am at Kallang Tennis Centre. Check the details"

      weekly = create(starts_at: "2026-12-17T08:00:00+08:00", repeats: true)
      weekly.first_lesson.update!(location_name: "Kallang Tennis Centre", location_detail: "Court 3")
      assert_includes Share.call(weekly)[:message], "at Kallang Tennis Centre · Court 3. Check the details"
    end

    def told = Notification.where(kind: "lesson_link_sent")

    test "whoever pays is told at once of a lesson sent to them, and it opens the link's page" do
      link = create
      notice = told.sole
      assert_equal [ users(:lisa), link.lesson, nil, "student" ], [ notice.user, notice.lesson, notice.recurring_series, notice.side ]
      message = Push::Words.new(notice).message
      assert_equal [ "Daniel sent you a lesson to accept", "Chloe's lesson on Wed 16 Dec, 8:00 am isn't booked until you accept it.",
                     link.url, "requests", false, t("2026-12-16 08:00") ],
                   [ message.title, message.body, message.address, message.channel, message.alarm, message.expires_at ]
      assert_not_includes "#{message.title} #{message.body}", link.display_code
    end

    test "a student who pays for themselves reads \"your\", and a weekly lesson is told once, with its day and first date" do
      create(student: { learner_id: learners(:marcus).id, payer_id: users(:marcus).id })
      assert_equal "Your lesson on Wed 16 Dec, 8:00 am isn't booked until you accept it.", Push::Words.new(told.sole).message.body

      link = create(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      notice = told.where(user: users(:lisa)).sole
      assert_equal [ link.first_lesson, link.recurring_series ], [ notice.lesson, notice.recurring_series ]
      message = Push::Words.new(notice).message
      assert_equal [ "Daniel sent you a weekly lesson to accept",
                     "Chloe's weekly lesson, Thursdays at 9:00 am from Thu 17 Dec, isn't booked until you accept it.", link.url ],
                   [ message.title, message.body, message.address ]
    end

    test "nobody is told of a link for a new student, nor of one that is refused" do
      create(student: { new: true })
      assert_equal "time_taken", refusal_code { create(starts_at: "2026-12-12T09:00:00+08:00") }
      assert_empty told
    end

    test "a link for a new student has no payer until it is claimed" do
      link = create(student: { new: true }, place_chosen_by: "student", location_name: "")
      lesson = link.lesson
      assert_equal "New student", lesson.learner.name
      assert_nil lesson.learner.user
      assert_nil lesson.payer
      assert_nil lesson.location_name
      assert_equal "student", link.place_chosen_by
      assert_equal "Hi, here's your lesson with me: Wed 16 Dec, 8:00 am. Check the details and accept here: " \
                   "hicoach.app/l/#{link.display_code}", Share.call(link)[:message]
      assert_nil Coach::LessonCard.call(lesson)[:payer_name]
    end

    test "the message says next lesson only to a student who has had or booked one before it" do
      message = -> { Share.call(create(starts_at: "2026-12-16T08:00:00+08:00"))[:message][/here's .* me/] }
      assert_equal "here's Chloe's next lesson with me", message.call
      Lesson.where(learner: learners(:chloe)).update_all(status: "declined")
      assert_equal "here's Chloe's lesson with me", message.call
    end

    test "somebody new is told apart on the coach's lists by the title typed, until they have a name" do
      title = ->(link) { Coach::LessonCard.call(link.first_lesson)[:new_student_title] }
      link = create(student: { new: true }, title: "Tall man from Tuesday")
      assert_equal "Tall man from Tuesday", title.(link)
      assert_nil title.(create(student: { new: true }, title: "", starts_at: "2026-12-16T10:00:00+08:00"))
      assert_nil title.(create(title: "Chloe's serve", starts_at: "2026-12-16T12:00:00+08:00")), "a student with a name"
      link.first_lesson.learner.update!(name: "Tom Lee")
      assert_nil title.(link.reload)
    end

    test "a series link waits with its first 4 weeks, skipping one that is taken" do
      link = create(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      series = link.recurring_series
      assert_equal [ "waiting_for_student", 4, 540 ], [ series.status, series.weekday, series.start_minute ]
      assert_equal [ t("2026-12-17 09:00"), t("2026-12-31 09:00"), t("2027-01-07 09:00") ],
                   series.lessons.order(:starts_at).map(&:starts_at)
      assert series.lessons.all? { _1.status == "waiting_for_student" }
      assert_match(/\AHi Lisa, here's Chloe's weekly lesson with me: Thursdays at 9:00 am from Thu 17 Dec, at Condo court/,
                   Share.call(link)[:message])
    end

    test "codes read the same with or without the hyphen, in any case, with I, L and O as 1, 1 and 0" do
      link = create
      assert_equal link, LessonLink.find_by_code(link.display_code.downcase)
      link.update!(code: "K7QM40XP21")
      assert_equal link, LessonLink.find_by_code("k7qm4-oxp2l")
    end

    test "when another booking takes the time, the link closes, the payer is told and so is the coach" do
      lesson = create.lesson
      booking = create_request(learner: :marcus, starts_at: t("2026-12-16 08:00"), ends_at: t("2026-12-16 09:00"))
      declined = Requests::AcceptBooking.new(coach, booking, now: now).call
      lesson.reload
      assert_equal "cancelled", lesson.status
      assert_equal "another_booking_accepted", lesson.cancellation.reason
      assert_equal "taken", lesson.lesson_link.closed_reason
      assert Notification.exists?(user: users(:lisa), kind: "time_taken", lesson: lesson)
      assert Notification.exists?(user: users(:daniel), kind: "link_taken", lesson: lesson)
      assert_includes declined.declined_names, "Lisa Moh"
    end

    test "a series link closes whole when one of its weeks is taken; a new student's link tells only the coach" do
      link = create(student: { new: true }, starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      booking = create_request(learner: :marcus, starts_at: t("2026-12-31 09:00"), ends_at: t("2026-12-31 10:00"))
      Requests::AcceptBooking.new(coach, booking, now: now).call
      series = link.recurring_series.reload
      assert_equal "cancelled", series.status
      assert series.lessons.all? { _1.status == "cancelled" }
      assert_equal "taken", link.reload.closed_reason
      assert_equal 1, Notification.where(kind: "link_taken").count
      assert_equal 0, Notification.where(kind: "time_taken", lesson: series.lessons).count
    end

    test "a link nobody confirmed closes at the lesson's end" do
      lesson = create.lesson
      assert_empty Expire.new(now: t("2026-12-16 08:59")).call
      assert_equal [ lesson ], Expire.new(now: t("2026-12-16 09:00")).call
      assert_equal "cancelled", lesson.reload.status
      assert_equal "no_answer_from_student", lesson.cancellation.reason
      assert_nil lesson.lesson_link.closed_reason
    end

    # A coach's regular didn't press Accept, and every week of the weekly lesson went without a word.
    test "a link that runs out tells the coach once, and nobody else" do
      expire = ->(at) { Expire.new(now: t(at)).call }
      told = -> { Notification.where(kind: "link_expired").order(:created_at).map { [ _1.user, Push::Words.for(_1).body ] } }
      create
      weekly = create(starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      create(student: { new: true }, starts_at: "2026-12-18T09:00:00+08:00")
      expire.("2026-12-16 08:59")
      assert_empty told.call

      3.times { expire.("2026-12-18 10:00") }
      assert_equal "cancelled", weekly.recurring_series.reload.status
      assert_equal [ [ users(:daniel), "Lisa didn't accept the lesson on Wed 16 Dec, 8:00 am in time, so it wasn't booked." ],
                     [ users(:daniel), "Lisa didn't accept your weekly lesson, Thursdays at 9:00 am, in time, so none of its lessons are booked. Send a new link if you still want it." ],
                     [ users(:daniel), "Nobody accepted the lesson on Fri 18 Dec, 9:00 am in time, so it wasn't booked." ] ], told.call
    end

    test "a link the coach took back, or that was declined or accepted, never says it ran out" do
      give_card(users(:lisa))
      back = create.lesson
      Lessons::CancelByCoach.new(coach, back, reason: nil, scope: "this_lesson", now: now).call
      Decline.new(create(starts_at: "2026-12-17T09:00:00+08:00"), users(:lisa), now: now).call
      Confirm.new(create(starts_at: "2026-12-18T09:00:00+08:00"), users(:lisa), now: now).call
      Expire.new(now: t("2026-12-20 10:00")).call
      assert_equal 0, Notification.where(kind: "link_expired").count
    end

    test "the coach withdraws a series link: the whole link closes; a new student's link tells nobody" do
      link = create(student: { new: true }, starts_at: "2026-12-17T09:00:00+08:00", repeats: true)
      first = link.recurring_series.lessons.order(:starts_at).first
      closed = Lessons::CancelByCoach.new(coach, first, reason: nil, scope: "this_lesson", now: now).call
      assert_equal 3, closed.size
      assert_equal "cancelled", link.recurring_series.reload.status
      assert_equal 0, Notification.where(kind: "lesson_cancelled_by_coach").count
      assert_equal 0, PenaltyPoint.where(lesson: closed).count
    end

    test "a holiday withdraws a link nobody has claimed, without listing it" do
      lesson = create(student: { new: true }, starts_at: "2026-12-19T09:00:00+08:00").lesson
      day = Date.new(2026, 12, 19)
      preview = Coach::HolidayPreview.new(coach, starts_on: day, ends_on: day, now: now)
      preview.call
      assert_equal [ lesson ], preview.unclaimed_links
      assert_not_includes preview.items.map(&:lesson), lesson
      Holidays::Set.new(coach, starts_on: day, ends_on: day, now: now).call
      assert_equal "cancelled", lesson.reload.status
    end

    test "the lesson details of a waiting link say who it waits for, and share it again" do
      link = create(student: { new: true })
      details = Coach::LessonDetails.new(coach, link.lesson, now: now).call
      assert_equal "Waiting for the new student to accept", details[:link][:waiting_line]
      assert_equal [ "Other students can still book this time until the new student accepts.",
                     "If the new student hasn't accepted by the end of the lesson, 9:00 am on Wed 16 Dec, the link closes." ],
                   details[:link][:lines]
      assert_equal "hicoach.app/l/#{link.display_code}", details[:link][:shown]
      assert_equal({ scopes: [ "this_lesson" ], price: nil }, details[:edit])
      assert_nil Coach::LessonDetails.new(coach, lessons(:marcus_today), now: now).call[:link]
    end
  end
end
