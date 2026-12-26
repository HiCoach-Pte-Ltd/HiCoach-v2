require "test_helper"

# The student's home (spec, "Student side, 8 Dec 2026"): the next lesson, what waits, the lessons
# of the next 4 weeks and the coaches, for everything the login pays for.
module Student
  class HomeTest < ActiveSupport::TestCase
    def now = t("2026-12-12 08:45")
    def coach = coach_profiles(:daniel)
    def home(user) = Home.new(users(user), now: now)

    test "Lisa's next lesson is Chloe's, named as hers, and opens its own page" do
      item = home(:lisa).next_lesson
      # Worded as the app's cards word it (App::Cards): the title, whose it is, the place.
      assert_equal [ "Chloe's backhand with Daniel", "Chloe", "Condo court, East Coast" ], item.values_at(:title, :who, :place)
      assert_equal [ "Today", "11:00 am", "1 h", nil ], item.values_at(:day, :time, :length, :line)
      assert_equal "/home/lessons/#{lessons(:chloe_today).id}", item[:path]
    end

    test "a card names the court, and a class's only to those with a place, not to someone waiting for one" do
      travel_to now
      lessons(:chloe_today).update!(location_detail: "Court 2")
      joined, full = %w[Court\ 3 Court\ 5].map do |court|
        GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: now + 1.day, ends_at: now + 25.hours, location_name: "Kallang Tennis Centre",
                           location_detail: court, capacity: 6, rates: [ { students: 1, hourly_rate_cents: 6000 } ])
      end
      GroupClassPlace.create!(group_class: joined, learner: learners(:chloe), payer: users(:lisa))
      wait = GroupClassWait.create!(group_class: full, learner: learners(:chloe), payer: users(:lisa))
      assert_equal "Condo court, East Coast · Court 2", home(:lisa).next_lesson[:place]
      cards = App::Cards.new(users(:lisa), now: now)
      assert_equal "Kallang Tennis Centre · Court 3", cards.booked(joined.places.sole)[:place]
      assert_equal "Kallang Tennis Centre", cards.wait(Agenda.new(users(:lisa), now: now).waits.find { _1.record == wait })[:place]
    end

    test "the lessons after it reach 4 weeks ahead, soonest first" do
      days = home(:lisa).later_lessons.map { _1[:day] }
      assert_includes days, "Sat 19 Dec"
      assert_includes days, "Sat 2 Jan"
      assert_operator days.index("Sat 19 Dec"), :<, days.index("Sat 2 Jan")
      assert_not_includes home(:lisa).later_lessons.map { _1[:path] }, "/home/lessons/#{lessons(:chloe_today).id}"
    end

    test "children in the same class, or in line for one, are listed by name, whoever was booked first" do
      travel_to now
      names = %w[Zoe Mia Ivy Eva Ada]
      children = names.map { |name| Learner.create!(name: name, birth_year: 2015).tap { GuardianLink.create!(parent: users(:lisa), learner: _1) } }
      joined, full = [ 1, 2 ].map do |days|
        GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: now + days.days, ends_at: now + days.days + 1.hour,
                           location_name: "Kallang Tennis Centre", capacity: 6, rates: [ { students: 1, hourly_rate_cents: 6000 } ])
      end
      children.each do |child|
        GroupClassPlace.create!(group_class: joined, learner: child, payer: users(:lisa))
        GroupClassWait.create!(group_class: full, learner: child, payer: users(:lisa))
      end
      agenda = Agenda.new(users(:lisa), now: now)
      assert_equal names.sort, agenda.upcoming.grep(GroupClassPlace).map { _1.learner.name }
      assert_equal names.sort, agenda.waits.map { _1.record.learner.name }
    end

    test "someone whose credit is all on lessons to come reads so, in the app too, until some is free again" do
      lines = lambda do
        web = home(:sarah_koh).coaches.sole.credit_lines
        assert_equal web, App::Home.new(users(:sarah_koh), now: now).call[:coaches].sole[:credit_lines]
        web
      end
      give_credit(users(:sarah_koh), 60)
      assert_equal [ "1 h of credit until 1 Jan 2030" ], lines.call

      lesson = create_confirmed(learner: :sarah_koh, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      travel_to(now) { Credits::Settle.new(lesson, now: now).call }
      assert_equal [ "Your 1 h of credit is on lessons you've booked." ], lines.call
      lesson.update!(status: "waiting_for_coach")
      assert_equal [ "Your 1 h of credit is on lessons you've booked or asked for." ], lines.call

      give_credit(users(:sarah_koh), 30)
      assert_equal [ "30 min of credit until 1 Jan 2030", "Another 1 h is kept for your coming lessons." ], lines.call

      CreditUse.update_all(status: "used")
      CreditBatch.where(minutes: 30).destroy_all
      assert_empty lines.call
    end

    test "for 8 weeks after the move, anyone with no coach reads what to do if they used the old app" do
      find = ->(at) { App::Home.new(User.create!(email: "#{SecureRandom.hex(4)}@example.sg", name: "Tom Ng"), now: at).find_coach[:line] }
      assert_equal Home::FIND_LINE, find.call(now)

      V1Import.create!(v1_table: "users", v1_id: SecureRandom.uuid, skip_reason: "never_confirmed", created_at: now)
      assert_equal "#{Home::FIND_LINE} #{Home::OLD_APP_LINE}", find.call(now + 55.days)
      assert_equal Home::FIND_LINE, find.call(now + 56.days)
    end

    test "a class weather stopped says so, and the lesson after it is the next one" do
      group_class = GroupClass.create!(coach_profile: coach, sport: sports(:tennis), starts_at: t("2026-12-12 08:00"), ends_at: t("2026-12-12 09:30"),
                                       location_name: "Kallang Tennis Centre", capacity: 4, rates: [ { students: 1, hourly_rate_cents: 6000 } ])
      GroupClassPlace.create!(group_class: group_class, learner: learners(:chloe), payer: users(:lisa))
      assert_equal [ "8:00 am", nil ], home(:lisa).next_lesson.values_at(:time, :line)

      group_class.update!(weather_stopped_at: t("2026-12-12 08:20"), weather_played_minutes: 30)
      assert_equal "11:00 am", home(:lisa).next_lesson[:time]
      assert_equal [ "8:00 am", "Stopped by weather." ], home(:lisa).later_lessons.first.values_at(:time, :line)
    end

    test "a lesson of the student's own names them by first name, and a lesson that has ended is gone" do
      marcus = Home.new(users(:marcus), now: t("2026-12-12 09:30"))
      today = "/home/lessons/#{lessons(:marcus_today).id}"
      assert_equal [ "Tennis with Daniel", "Marcus" ], marcus.next_lesson.values_at(:title, :who)
      assert_equal today, marcus.next_lesson[:path]
      assert_not_equal today, Home.new(users(:marcus), now: t("2026-12-12 10:00")).next_lesson&.dig(:path)
    end

    test "a lesson link sent to Lisa waits for her and opens the link page" do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      CoachStudent.create!(coach_profile: coach, payer: users(:lisa), learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
      params = ActionController::Parameters.new(
        student: { learner_id: learners(:chloe).id, payer_id: users(:lisa).id },
        starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
        place_chosen_by: "coach", location_name: "Condo court, East Coast", court_booker: "student", title: "Chloe's serve"
      )
      link = LessonLinks::Create.new(coach, params, now: now).call

      item = home(:lisa).waiting_for_you.first
      assert_equal [ "Chloe's serve with Daniel", "Chloe" ], item.values_at(:title, :who)
      assert_equal [ "Wed 16 Dec", "8:00 am" ], item.values_at(:day, :time)
      assert_equal "/l/#{link.display_code}", item[:path]
      assert_empty home(:lisa).later_lessons.select { _1[:title].include?("serve") }
    end

    test "Daniel's request to move a lesson waits for Lisa" do
      RescheduleRequest.create!(lesson: lessons(:chloe_dec_19), requested_by: users(:daniel), scope: "this_lesson",
                                new_starts_at: t("2026-12-20 09:00"), new_ends_at: t("2026-12-20 10:00"))
      item = home(:lisa).waiting_for_you.first
      assert_equal "Move to Sun 20 Dec, 9:00 am?", item[:line]
      assert_equal "/home/lessons/#{lessons(:chloe_dec_19).id}", item[:path]
      assert_empty home(:lisa).waiting_for_coach
      # Listed once: not again among the lessons that are coming up.
      assert_not_includes home(:lisa).later_lessons.map { _1[:path] }, item[:path]
      assert_includes home(:lisa).later_lessons.map { _1[:day] }, "Sat 2 Jan"
    end

    test "Alex's own request to move a lesson waits for Daniel" do
      lines = home(:alex).waiting_for_coach.map { _1[:line] }
      assert_includes lines, "Asked to move to Sun 13 Dec, 7:00 am."
      assert_empty home(:alex).waiting_for_you
    end

    test "a booking Daniel hasn't answered waits for him and isn't among the booked lessons" do
      request = create_request(learner: :marcus, starts_at: t("2026-12-15 09:00"), ends_at: t("2026-12-15 10:00"))
      marcus = home(:marcus)
      item = marcus.waiting_for_coach.find { _1[:path] == "/home/lessons/#{request.id}" }
      assert_nil item[:line]
      assert_equal [ "Tue 15 Dec", "9:00 am" ], item.values_at(:day, :time)
      assert_not_includes marcus.later_lessons.map { _1[:path] }, item[:path]
    end

    test "a weekly request is one line" do
      series = recurring_series(:sarah_koh_wednesdays)
      [ "2026-12-16", "2026-12-23" ].each do |day|
        create_request(learner: :sarah_koh, starts_at: t("#{day} 19:00"), ends_at: t("#{day} 20:00"),
                       recurring_series: series, series_usual_starts_at: t("#{day} 19:00"), created_via: "series")
      end
      cards = home(:sarah_koh).waiting_for_coach.select { _1[:kind] == "lesson" }
      assert_equal [ [ "Wed 16 Dec", "7:00 pm", "Every Wednesday." ] ], cards.map { _1.values_at(:day, :time, :line) }
    end

    test "a weekly request from the booking page has no lesson yet: one line that opens its own page" do
      sarah = home(:sarah_koh)
      item = sarah.waiting_for_coach.sole
      assert_equal [ "Wed 16 Dec", "7:00 pm", "Tennis with Daniel", "Every Wednesday.",
                     "/home/requests/#{recurring_series(:sarah_koh_wednesdays).id}" ],
                   item.values_at(:day, :time, :title, :line, :path)
      assert_includes sarah.coaches.map(&:name), "Daniel Reyes"
      assert_not sarah.empty?
    end

    test "Lisa's coach is Daniel, with his booking page and chat" do
      card = home(:lisa).coaches.sole
      assert_equal "Daniel Reyes", card.name
      assert_equal "/#{coach.slug}", card.booking_path
      assert_equal "/chat/#{coach.slug}", card.chat_path
      assert_empty card.credit_lines
    end

    test "the coach's card says the credit Lisa has with him" do
      CreditBatch.create!(payer: users(:lisa), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 180,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 10, 1))
      CreditBatch.create!(payer: users(:marcus), coach_profile: coach, sport: sports(:tennis), source: "package", minutes: 60,
                          added_at: t("2026-12-01 10:00"), expires_on: Date.new(2027, 10, 1))
      assert_equal [ "3 h of credit until 1 Oct 2027" ], home(:lisa).coaches.sole.credit_lines
    end

    # The website has no notices, so Home says what became of a request.
    test "a request that wasn't booked says why for a week, or until something newer is asked for" do
      # Fixtures are made at the real time of the test, after its own.
      Lesson.update_all(created_at: now - 1.day)
      RecurringSeries.update_all(created_at: now - 1.day)
      at = t("2026-12-16 08:00")
      asked = 3.times.map { |n| create_request(learner: :marcus, starts_at: at + n.hours, ends_at: at + (n + 1).hours) }
      told = [ "booking_declined", "time_taken", "request_expired" ].zip(asked, %w[declined declined cancelled])
      told.each do |kind, lesson, status|
        lesson.update!(status: status)
        Notification.create!(user: users(:marcus), kind: kind, lesson: lesson, created_at: now, data: { starts_at: lesson.starts_at.iso8601 })
      end
      cards = home(:marcus).not_booked
      assert_equal [ "Daniel couldn't take this time.", "This time was taken first. Nothing is charged.", "Daniel didn't answer in time." ],
                   cards.map { _1[:line] }
      assert_equal asked.map { "/home/lessons/#{_1.id}" }, cards.map { _1[:path] }
      assert_empty Home.new(users(:marcus), now: now + 8.days).not_booked

      create_request(learner: :marcus, starts_at: at + 5.hours, ends_at: at + 6.hours, created_at: now + 1.minute)
      assert_empty home(:marcus).not_booked
    end

    test "a weekly request that wasn't booked opens its own page, and a new student's Home isn't empty" do
      series = recurring_series(:sarah_koh_wednesdays)
      RecurringSeries.update_all(created_at: now - 1.day)
      Requests::DeclineSeries.new(coach, series, now: now).call
      Notification.where(kind: "series_declined").update_all(created_at: now)
      page = Home.new(series.payer, now: now)
      assert_equal [ [ "weekly_request", "/home/requests/#{series.id}", "Daniel couldn't take this time." ] ],
                   page.not_booked.map { _1.values_at(:kind, :path, :line) }
      assert_not page.empty?
    end

    test "a weekly request's page says who had the time, or that the coach didn't answer, with the way to another time" do
      CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
      series = recurring_series(:sarah_koh_wednesdays)
      { "time_taken" => [ "declined", LessonPage::TAKEN_LINE ],
        "request_expired" => [ "cancelled", "Daniel didn't answer in time. Nothing is charged." ] }.each do |kind, (status, line)|
        series.update!(status: status)
        notice = Notification.create!(user: series.payer, kind: kind, recurring_series: series, data: { starts_at: series.first_starts_at.iso8601 })
        page = WeeklyRequestPage.new(series, series.payer)
        assert_equal line, page.intro
        assert page.other_times_query
        coach.user.update_columns(switched_off_at: Time.current)
        assert_nil WeeklyRequestPage.new(series.reload, series.payer).other_times_query, "his page isn't found then"
        coach.user.update_columns(switched_off_at: nil)
        series.reload
        notice.destroy!
      end
      # Taken back: nobody was told, and there is nothing to pick again.
      page = WeeklyRequestPage.new(series, series.payer)
      assert_equal "This request is no longer waiting.", page.intro
      assert_nil page.other_times_query
    end

    # Someone with only the website gets no notice of a renewal, so the coach's card says it.
    def renewing_package(left_minutes:, **attributes)
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      purchase = PackagePurchase.create!({ package: package, coach_profile: coach, sport: package.sport, payer: users(:lisa), hours: 10,
                                           price_cents: 95_500, expiry_weeks: 52, payout: "per_lesson", status: "paid", auto_renew: true,
                                           paid_at: t("2026-12-10 09:00"), charged_cents: 95_500 }.merge(attributes))
      batch = give_credit(users(:lisa), 600, package_purchase: purchase)
      batch.update_columns(minutes: left_minutes) # what is left of it, without the lessons that used the rest
      purchase
    end

    def renewal_lines = home(:lisa).coaches.sole.renewals.map(&:line)

    test "the coach's card says when a package last renewed, and what its last hour will take from the card" do
      give_card(users(:lisa))
      older = renewing_package(left_minutes: 0, renewed_at: t("2026-12-10 09:00"))
      purchase = renewing_package(left_minutes: 90, renewed_from: older)
      with_payments do
        renewed = "Your 10 hours of tennis renews automatically. It last renewed on Thu 10 Dec for S$955."
        assert_equal [ renewed ], renewal_lines
        purchase.credit_batch.update!(minutes: 60)
        assert_equal [ "#{renewed} It is down to its last hour: once that is booked, S$955 is taken from your card. " \
                       "Your weekly lesson can book it by itself, as soon as Sun 13 Dec." ], renewal_lines

        purchase.package.update!(price_cents: 99_000)
        assert_equal [ "#{renewed} Daniel has changed it since, so you are asked before anything is bought." ], renewal_lines
        purchase.package.update!(price_cents: 95_500)
        users(:lisa).payment_cards.each { _1.update!(expiry_year: 2025) }
        assert_equal [ "#{renewed} It needs a saved card to renew." ], renewal_lines
      end
    end

    test "a package's last hour says when the weekly lesson can book it by itself" do
      give_card(users(:lisa))
      renewing_package(left_minutes: 60)
      line = "It is down to its last hour: once that is booked, S$955 is taken from your card."
      with_payments do
        # Chloe's Saturday lessons are made up to Fri 8 Jan. The one of Sat 9 Jan is made 27 days before it.
        assert renewal_lines.sole.end_with?("#{line} Your weekly lesson can book it by itself, as soon as Sun 13 Dec."), renewal_lines.sole
        chloe = RecurringSeries.find_by!(payer: users(:lisa), status: "active")
        chloe.update!(ends_on: Date.new(2027, 1, 8))
        assert renewal_lines.sole.end_with?(line), "no week is left to book"
        chloe.update!(ends_on: nil, status: "cancelled")
        assert renewal_lines.sole.end_with?(line)
      end
    end

    test "a package that didn't renew stays on the coach's card with the way to buy it, for 4 weeks or until it is bought" do
      give_card(users(:lisa))
      purchase = renewing_package(left_minutes: 0)
      purchase.package.update!(price_cents: 99_000)
      travel_to(now) { with_payments { Packages::Renew.new(purchase, now: now).call } }
      link = PackageLink.find_by!(package: purchase.package)

      stopped = home(:lisa).coaches.sole.not_renewed.sole
      assert_equal [ "Your 10 hours of tennis with Daniel didn't renew. Daniel has changed it. You can buy it again at the new price.",
                     "See the package", "/p/#{link.display_code}" ], [ stopped.line, stopped.button, stopped.path ]
      assert_empty Home.new(users(:lisa), now: now + 29.days).coaches.sole.not_renewed

      link.update!(cancelled_at: now)
      assert_nil home(:lisa).coaches.sole.not_renewed.sole.button
      renewing_package(left_minutes: 600, package: purchase.package, paid_at: now + 1.hour)
      assert_empty Home.new(users(:lisa), now: now + 2.hours).coaches.sole.not_renewed
    end

    test "a declined renewal says so on the coach's card, to its buyer only" do
      give_card(users(:lisa))
      purchase = renewing_package(left_minutes: 0)
      travel_to(now) do
        with_payments do |fake|
          fake.decline_with = "issuer_declined"
          Packages::Renew.new(purchase, now: now).call
        end
      end
      stopped = home(:lisa).coaches.sole.not_renewed.sole
      assert_match(/\AWe couldn't take S\$955 from your card to renew your 10 hours of tennis with Daniel\./, stopped.line)
      assert_equal "Buy it again", stopped.button
      assert_empty home(:marcus).coaches.flat_map(&:not_renewed)
    end

    # Spec, small choice 2 of 21 Dec 2026: hicoach.app gets the student app's shorter words.
    test "Home on hicoach.app says what the app's Home says" do
      travel_to now do
        lisa = home(:lisa)
        app = App::Home.new(users(:lisa), now: now).call
        said = ->(cards) { cards.map { _1.except(:path) } }
        assert_equal app[:next_lesson], lisa.next_lesson.except(:path)
        assert_equal [ app[:waiting_for_you], app[:waiting_for_coach] ], [ said.(lisa.waiting_for_you), said.(lisa.waiting_for_coach) ]
        assert_equal app[:coaches].map { _1[:credit_lines] }, lisa.coaches.map(&:credit_lines)
      end
    end

    test "someone new has an empty home" do
      user = User.create!(email: "new.person@example.sg", name: "New Person", password: "correct-horse", roles: [ "student" ])
      new_home = Home.new(user, now: now)
      assert new_home.empty?
      assert_nil new_home.next_lesson
      assert_not home(:lisa).empty?
    end
  end
end
