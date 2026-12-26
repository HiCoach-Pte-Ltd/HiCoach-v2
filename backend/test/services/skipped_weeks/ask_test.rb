require "test_helper"

module SkippedWeeks
  # Another time for a skipped week (spec, "Picking another time for a skipped week", Joshua, 9 Dec
  # 2026). Sat 12 Dec 2026, 8:45 am: Lisa pays for her daughter Chloe's Saturday 11:00 am lessons with
  # Daniel. Daniel's own holiday, Thu 24 to Sun 27 Dec, skips Sat 26 Dec.
  class AskTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def daniel = users(:daniel)
    def lisa = users(:lisa)
    def chloe = learners(:chloe)
    def series = recurring_series(:chloe_saturdays)

    def boxing_day(user = lisa, at: now) = SkippedWeeks.for_user(user, now: at).find { _1.starts_at == t("2026-12-26 11:00") }

    # The first n times Daniel is free for an hour on the page that picks another time.
    def free_times(n, week = boxing_day)
      Student::SkippedWeekPage.new(week, lisa, now: now).days.flat_map(&:slots).first(n).map { Time.zone.iso8601(_1.value) }
    end

    def ask(times, user: lisa, week: boxing_day, at: now, note: nil)
      Ask.new(user, week, times: times, note: note, now: at).call.lesson
    end

    def refusal(...) = assert_raises(::Requests::Refused) { ask(...) }

    test "the week Daniel's holiday skipped can have another time picked for 4 weeks" do
      week = boxing_day
      assert_equal [ series, "holiday", t("2027-01-23 11:00") ], [ week.series, week.reason, week.pick_by ]
      assert_equal [ week ], SkippedWeeks.for_user(lisa, now: now).select { _1.series == series }
      assert_empty SkippedWeeks.for_user(users(:alex), now: now).select { _1.series == series }
      assert_nil boxing_day(at: t("2027-01-23 11:00"))
      assert_equal week.id, boxing_day(at: t("2027-01-23 10:59")).id
    end

    # Nothing is booked for the week, so its own page is where to pick again, not a new lesson at the booking page's price.
    test "another time that came to nothing sends the parent back to the week's page while one can be picked, then to the booking page" do
      travel_to now
      CoachSport.create!(coach_profile: coach, sport: series.sport, hourly_rate_cents: 8000)   # his booking page is open
      time = free_times(1).first
      lesson = ask([ time ])
      week, book = "/my/weeks/#{series_weeks(:chloe_dec_26_holiday).id}", "/my/coaches/daniel-reyes/book"
      note = ->(kind) do
        said = Push::Words.for(Notify.record(user: lisa, kind: kind, lesson: lesson, data: { starts_at: time.iso8601, ends_at: (time + 1.hour).iso8601 }))
        [ said.body[/Pick .*/], said.address.split("?").first ]
      end
      button = ->(user) do
        page = Student::LessonPage.new(Lesson.find(lesson.id), user, now: Time.current)
        Student::App::Changes.other_times(page, week: page.skipped_week)&.fetch(:address)&.split("?")&.first
      end
      assert_nil button.(lisa), "it still waits"

      lesson.update!(status: "declined")
      pick = [ "Pick another time for the skipped week.", week ]
      assert_equal [ pick, [ "Pick a new time for the skipped week.", week ], pick ], %w[booking_declined time_taken request_expired].map(&note)
      assert_equal week, button.(lisa)

      # Another time asked for since: the week is taken care of.
      again = ask([ free_times(2).last ])
      assert_equal [ "Pick another time on Daniel's booking page.", book ], note.("booking_declined")
      Requests::TakeBack.new(lisa, again, now: now).call
      assert_equal pick, note.("booking_declined")

      travel_to t("2027-01-23 11:00")
      assert_equal [ [ "Pick another time on Daniel's booking page.", book ], [ "Pick a new time on Daniel's booking page.", book ] ],
                   %w[booking_declined time_taken].map(&note)
      assert_equal book, button.(lisa)
    end

    test "with travel time, a time next to another lesson is neither shown nor taken" do
      next_to_chloe = t("2027-01-02 10:00")   # Chloe's own lesson is at 11:00 that day
      assert_includes free_times(200), next_to_chloe
      coach.update!(travel_minutes: 15)
      assert_not_includes free_times(200), next_to_chloe
      assert_equal "slot_not_offered", refusal([ next_to_chloe ]).code
    end

    # Spec, "The length of a booked lesson, 11 Dec 2026".
    test "the times start on the hour and the half hour, as long as the weekly lesson" do
      half_past = t("2026-12-16 07:30")
      assert_includes free_times(200), half_past
      assert_equal "slot_not_offered", refusal([ t("2026-12-16 07:15") ]).code
      assert_equal [ half_past, half_past + 1.hour ], ask([ half_past ]).then { [ _1.starts_at, _1.ends_at ] }
    end

    # The figures in the words are what the lesson asked for then costs.
    test "the page says the distance charge, and the price of a time after a price rise" do
      series.update!(surcharge_cents: 1000, surcharge_km: 5, next_rate_cents: 9000, next_rate_from: t("2027-01-01 00:00"))
      said = Student::SkippedWeekPage.new(boxing_day, lisa, now: now).intro_lines.last
      assert_includes said, "The lesson costs S$80, or S$90 if every time you pick is on or after Fri 1 Jan, plus a S$10 distance charge, as the weekly lesson does."
      coach.update!(reschedule_times_limit: 1)
      said = Student::SkippedWeekPage.new(boxing_day, lisa, now: now).intro_lines.last
      assert_includes said, "The lesson costs S$80, or S$90 for a time from Fri 1 Jan, plus a S$10 distance charge, as the weekly lesson does."
      before, after = free_times(200).partition { _1 < series.next_rate_from }.map(&:first)
      [ [ before, 9000 ], [ after, 10_000 ] ].each do |time, cents|
        lesson = ask([ time ])
        assert_equal cents, Lessons::Payment.new(lesson, now: now).card_cents
        Requests::TakeBack.new(lisa, lesson, now: now).call
      end
    end

    # Spec, "Promo codes", rule 15: a code stays on a lesson that changes.
    test "another time keeps the weekly lesson's promo code, and the page says the price after it" do
      code = PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50)
      series.update!(promo_code: code)
      assert_includes Student::SkippedWeekPage.new(boxing_day, lisa, now: now).intro_lines.last, "The lesson costs S$40, as the weekly lesson does."
      lesson = ask(free_times(1))
      assert_equal [ code, 4000 ], [ lesson.promo_code, PromoCodes::Price.after_cents(lesson.promo_code, lesson.price_cents) ]
    end

    test "another time keeps the most a HiCoach code takes off the weekly lesson, or none when that was agreed" do
      series.update!(promo_code: PromoCode.create!(code: "HALF50", percent_off: 50), promo_most_cents: nil)
      lesson = ask(free_times(1))
      assert_nil lesson.promo_most_cents
      lesson.update!(status: "declined")
      series.update!(promo_most_cents: 8000)
      assert_equal 8000, ask(free_times(1), at: now + 1.minute).promo_most_cents
    end

    test "a first-lesson-only code goes on another time only while no lesson has taken it" do
      code = PromoCode.create!(code: "FIRST50", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
      series.update!(promo_code: code)
      lesson = ask(free_times(1))
      assert_equal code, lesson.promo_code
      assert_nil series.promo_code_for(t("2027-01-02 11:00")), "the other time took the first lesson's discount"
      lesson.update!(status: "declined")
      assert_equal code, series.promo_code_for(t("2027-01-02 11:00")), "a declined request leaves it for the next lesson"

      series.lessons.first.update!(promo_code: code)
      assert_nil ask(free_times(1), at: now + 1.minute).promo_code
    end

    test "asking makes one booking that offers the times, and Daniel is told" do
      times = free_times(2)
      lesson = ask(times, note: "Any morning works")
      assert_equal [ "waiting_for_coach", "skipped_week", series, t("2026-12-26 11:00"), lisa, chloe, 8000, 60 ],
                   [ lesson.status, lesson.created_via, lesson.make_up_series, lesson.make_up_usual_starts_at, lesson.payer,
                     lesson.learner, lesson.rate_cents, lesson.duration_minutes ]
      assert_nil lesson.recurring_series
      assert_equal times, lesson.times.map(&:starts_at)
      assert_equal times.first, lesson.starts_at
      assert lesson.several_times?
      assert_equal "Any morning works", lesson.student_note_for_coach
      note = Notification.find_by!(user: daniel, kind: "booking_requested")
      assert_equal [ "2026-12-26", "Chloe", 2 ], [ note.data["skipped_date"], note.data["learner_name"], note.data["times"].size ]
      assert_nil boxing_day, "the week leaves the list while the request waits"
      assert_includes ::Coach::Requests.waiting_bookings(coach), lesson
      # The answer deadline is the last time's.
      assert_equal times.last - 1.hour, lesson.answer_by
    end

    test "one time makes a plain booking" do
      lesson = ask(free_times(1))
      assert_not lesson.several_times?
      assert_empty lesson.booking_times
      assert_nil Notification.find_by!(kind: "booking_requested").data["times"]
    end

    test "refusals: no time, a time that isn't free, a time twice, too many times, and a second request" do
      times = free_times(3)
      assert_equal "book_times", refusal([]).code
      assert_equal "book_times", refusal([ nil ]).code
      assert_equal [ "Pick at least one time.", "Pick no more than 12 times." ], [ refusal([]), refusal([ t("2026-12-15 07:00") ] * 13) ].map(&:message)
      assert_equal "slot_not_offered", refusal([ t("2026-12-15 03:00") ]).code
      assert_equal "slot_not_offered", refusal([ times.first, times.first ]).code
      assert_equal "slot_not_offered", refusal([ t("2027-01-20 07:00") ]).code, "more than 4 weeks ahead"
      coach.update!(reschedule_times_limit: 2)
      error = refusal(times)
      assert_equal [ "too_many_times", Copy.too_many_times(2) ], [ error.code, error.message ]
      assert_equal "text_too_long", refusal(times.first(1), note: "x" * 301).code
      BlockedWords.stub(:found_in, ->(text) { text[/banana/] }) do
        assert_includes refusal(times.first(1), note: "You banana").message, "“banana”"
      end
      assert_equal 0, Lesson.where(created_via: "skipped_week").count

      week = boxing_day
      ask(times.first(2), week: week)
      assert_equal "week_not_open", refusal(times.last(1), week: week).code
    end

    test "who owes for a lesson can't ask for another time until it is paid" do
      give_card(lisa)
      times = free_times(1)
      with_payments do
        owed = UnpaidCharge.create!(lesson: lessons(:marcus_today), payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        assert_equal "payment_owed", refusal(times).code
        owed.update!(paid_at: now)
        assert_equal "waiting_for_coach", ask(times).status
      end
    end

    test "a coach who takes no requests to move a lesson still takes these" do
      coach.update!(reschedule_times_limit: 0)
      assert_equal Ask::MAX_TIMES, Ask.limit(coach)
      assert ask(free_times(3)).several_times?
    end

    test "every skipped week counts, also one of the student's own holiday" do
      StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 19), now: now).call
      weeks = SkippedWeeks.for_user(lisa, now: now).select { _1.series == series }
      assert_equal [ [ t("2026-12-19 11:00"), "student_holiday" ], [ t("2026-12-26 11:00"), "holiday" ] ],
                   weeks.map { [ _1.starts_at, _1.reason ] }
      # Daniel is free on Sat 19 Dec, but Chloe is away: no other time that day is suggested.
      assert_empty Student::SkippedWeekPage.new(weeks.first, lisa, now: now).suggestions.map(&:label).grep(/19 Dec/)
    end

    test "the other parent asks: Lisa, who pays, is told" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
      lesson = ask(free_times(1), user: tom, week: boxing_day(tom))
      assert_equal lisa, lesson.payer
      note = Notification.find_by!(user: lisa, kind: "lesson_changed_by_parent")
      assert_equal [ "asked_for_another_time", "Tom Lee", "2026-12-26" ], note.data.values_at("change", "parent_name", "skipped_date")
    end

    test "the other parent asks: both are told Daniel's answer, and only Lisa once she removes him" do
      tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [])
      ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
      time = free_times(1).first
      told = lambda do |kind, people: [ lisa, tom ], &answer|
        lesson = ask([ time ], user: tom, week: boxing_day(tom))
        answer.call(lesson)
        assert_equal people.to_set, Notification.where(kind: kind, lesson: lesson).map(&:user).to_set, kind
      end
      told.call("booking_declined") { ::Requests::DeclineBooking.new(coach, _1, now: now).call }
      told.call("request_expired") { ::Requests::Lapse.new(now: time - 1.hour).call }
      told.call("time_taken") do
        marcus = create_request(learner: :marcus, starts_at: time, ends_at: time + 1.hour, created_at: now)
        ::Requests::AcceptBooking.new(coach, marcus, now: now).call
        marcus.update!(status: "declined")
      end
      told.call("booking_accepted") do |lesson|
        ::Requests::AcceptBooking.new(coach, lesson, now: now).call
        assert_equal tom, lesson.events.first.user, "its history says who asked"
        Lessons::CancelByStudent.new(lisa, lesson.reload, scope: "this_lesson", now: now).call
      end
      told.call("booking_declined", people: [ lisa ]) do |lesson|
        ParentLinks.remove(lisa, chloe, tom.id)
        ::Requests::DeclineBooking.new(coach, lesson, now: now).call
      end
    end

    test "Daniel accepts one of the times: the lesson is booked there" do
      times = free_times(2)
      lesson = ask(times)
      error = assert_raises(::Requests::Refused) { ::Requests::AcceptBooking.new(coach, lesson, now: now).call }
      assert_equal "pick_a_time", error.code
      error = assert_raises(::Requests::Refused) { ::Requests::AcceptBooking.new(coach, lesson, now: now, starts_at: t("2026-12-15 03:00")).call }
      assert_equal "pick_a_time", error.code

      ::Requests::AcceptBooking.new(coach, lesson, now: now, starts_at: times.last).call
      lesson.reload
      assert_equal [ "confirmed", times.last, times.last + 1.hour ], [ lesson.status, lesson.starts_at, lesson.ends_at ]
      assert_equal times.last.iso8601, Notification.find_by!(user: lisa, kind: "booking_accepted").data["starts_at"]
      assert_nil boxing_day, "a booked time keeps the week off the list"
    end

    test "a time taken since can't be picked; the others can, and the request goes only when none is left" do
      first, second = free_times(2)
      lesson = ask([ first, second ])
      marcus = create_request(learner: :marcus, starts_at: first, ends_at: first + 1.hour, created_at: now)
      ::Requests::AcceptBooking.new(coach, marcus, now: now).call
      assert_equal "waiting_for_coach", lesson.reload.status
      lesson.learner.update!(name: "Chloe Moh")
      entry = ::Coach::Requests.new(coach).call(now: now)[:requests].find { _1[:id] == lesson.id }
      assert_equal [ false, true ], entry[:times].map { _1[:free] }
      assert_equal "Instead of Chloe's Sat 26 Dec lesson, which was skipped.", entry[:make_up_line]
      error = assert_raises(::Requests::Refused) { ::Requests::AcceptBooking.new(coach, lesson, now: now, starts_at: first).call }
      assert_equal "time_not_free", error.code

      alex = create_request(learner: :alex, starts_at: second, ends_at: second + 1.hour, created_at: now)
      ::Requests::AcceptBooking.new(coach, alex, now: now).call
      assert_equal "declined", lesson.reload.status
      assert Notification.exists?(user: lisa, kind: "time_taken", lesson: lesson)
    end

    test "it lapses when the last time can't be picked any more" do
      first, second = free_times(2)
      skip "the first two free times are an hour apart at most" if second - first < 2.hours

      lesson = ask([ first, second ])
      ::Requests::Lapse.new(now: first - 30.minutes).call
      assert_equal "waiting_for_coach", lesson.reload.status
      ::Requests::Lapse.new(now: second - 1.hour).call
      assert_equal "cancelled", lesson.reload.status
    end

    test "removing the holiday that skipped the week leaves a week with another time picked as it is" do
      ask(free_times(1))
      Holidays::Change.new(coach_holidays(:daniel_christmas), now: now).call
      week = SeriesWeek.find_by!(recurring_series: series, usual_starts_at: t("2026-12-26 11:00"))
      assert_equal "skipped", week.status
      assert_not series.lessons.exists?(starts_at: t("2026-12-26 11:00"))
    end

    test "removing the student's own holiday leaves a week with another time picked cancelled" do
      holiday = StudentHolidays::Set.new(lisa, learners: [ chloe ], starts_on: Date.new(2026, 12, 19), ends_on: Date.new(2026, 12, 19),
                                               now: now).call.sole
      week = SkippedWeeks.for_user(lisa, now: now).find { _1.starts_at == t("2026-12-19 11:00") }
      ask(free_times(1, week), week: week)
      done = StudentHolidays::Change.new(holiday, by: lisa, now: now).call
      assert_equal [ [ lessons(:chloe_dec_19), "made_up" ] ], done.staying.map { [ _1.lesson, _1.why ] }
      assert_equal "cancelled", lessons(:chloe_dec_19).reload.status
    end

    test "a coach whose account is switched off can't be asked for another time" do
      times = free_times(1)
      daniel.update_columns(switched_off_at: now)
      assert_equal "coach_off", refusal(times).code
      assert_empty Lesson.where(created_via: "skipped_week")
    end
  end
end
