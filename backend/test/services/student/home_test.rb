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

    test "the lessons after it reach 4 weeks ahead, soonest first" do
      days = home(:lisa).later_lessons.map { _1[:day] }
      assert_includes days, "Sat 19 Dec"
      assert_includes days, "Sat 2 Jan"
      assert_operator days.index("Sat 19 Dec"), :<, days.index("Sat 2 Jan")
      assert_not_includes home(:lisa).later_lessons.map { _1[:path] }, "/home/lessons/#{lessons(:chloe_today).id}"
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
