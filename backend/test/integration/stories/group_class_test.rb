require "test_helper"

# Chloe's group class, across the sides people use: Daniel makes the class in the coach app, Lisa and the other
# parents join on hicoach.app (the class's link page), and the student API reads and leaves the waiting list. Each
# step checks what that person sees or is sent. The phones' notices go to Push::Fake and the cards to the fake
# gateway, so nothing leaves the test.
#
# 1. Daniel makes a class, Lisa joins Chloe with a card held at once, Daniel is told and sees Chloe, a second
#    student joins, the class runs and each is charged the price for two, and Daniel's wallet shows it.
# 2. The class fills up. A parent who tries to join is turned away and joins the waiting list instead, choosing
#    "Join automatically", with nothing held on her card (a parent with no saved card can't choose that). A place
#    is given up free: the first in line is in the class with her card held, and she and Daniel are told. The one
#    behind stays in line and is never charged.
# 3. Chloe gives her place up late, after joining automatically has stopped (3 hours before the class). Everyone
#    in line is told instead, whichever way they wait; the first to take the place has it and pays as for any
#    place, the other is told it has gone, and Lisa pays nothing for Chloe's place and is told.
# 4. Nina's card is declined when a place opens: she is told why and comes off the list, and the place and the hold
#    go to Alex, next in line.
# 5. A place given from the list can be given up free for an hour, even after free cancelling has ended.
#
# The amounts are the spec's own, written out: the class is S$60 an hour each for two and S$50 each for three, so
# S$60 is held (the most a place can cost), S$60 is charged with two in the class and S$50 with three. HiCoach's
# fee is 3.6% + S$1 off the coach's side (requirements.md, "Paying for a class"): Daniel receives S$56.84 of S$60
# (6000 - 216 - 100) and S$47.20 of S$50.
#
# The waiting list is the spec's two-choice list (requirements.md, "The waiting list: two choices", built 16 Dec
# 2026): "Join automatically" until 3 hours before the class, and "Tell me when there's a place". The lines that
# pinned the single list and its 2 hours were changed with it. The two ways side by side, the order between them
# and a weekly class's list for each week are in test/services/group_classes/waiting_list_test.rb.
class GroupClassStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PAGE = "/daniel-reyes".freeze
  TITLE = "Beginners' clinic".freeze

  HOLD_CENTS = 6000
  FOR_TWO_CENTS = 6000
  FOR_THREE_CENTS = 5000
  DANIEL_GETS_FOR_TWO_CENTS = 5684
  DANIEL_GETS_FOR_THREE_CENTS = 4720

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  # Daniel teaches tennis at S$80 an hour, with a 24-hour free cancellation, and Chloe (Lisa's daughter) is
  # already his student. The other parents have a card saved, a phone that takes notices and a password of the
  # test's own. Lisa adds her card herself in the first story.
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    daniel.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
    %i[lisa marcus priya nina alex sarah_koh ravi_nair].each { users(_1).update!(password: "correct-horse") }
    %i[marcus priya nina alex sarah_koh].each { give_card(users(_1)) }
    %i[daniel lisa marcus priya nina alex sarah_koh].each { give_phone(users(_1)) }
  end

  def notices(headers)
    get "/api/v1/notifications", headers: headers
    assert_response :ok
    response.parsed_body["notifications"].map { _1.values_at("title", "body", "side") }
  end

  # What the phones of one person were sent: [title, words, app address].
  def pushed(fake, user)
    fake.sent.select { _1.first.user == user }.map { _1.last.then { |m| [ m.title, m.body, m.address ] } }
  end

  def wallet(headers)
    get "/api/v1/coach/wallet", headers: headers
    assert_response :ok
    response.parsed_body
  end

  # The words on the page just fetched, so a failed check shows what the page said and not its whole HTML.
  def page_text = css_select("main").text.squish

  # Fails with the words that are missing and the start of what the page does say.
  def page_says(words) = assert(page_text.include?(words), "the page doesn't say \"#{words}\". It says: #{page_text.first(300)}")

  def sign_in_as(user, return_to)
    reset!
    post "/auth/password", params: { email: users(user).email, password: "correct-horse", return_to: return_to }
    assert_redirected_to return_to
  end

  # Wed 16 Dec, 8 to 9 am, up to 3 students and at least 2: S$60 each for two, S$50 each for three. Daniel makes
  # it in the coach app on Sat 12 Dec, 8:45 am, and lists it on his booking page. Returns the class.
  def daniel_makes_the_class(daniel_headers)
    travel_to(t("2026-12-12 08:45")) do
      post "/api/v1/coach/group_classes", headers: daniel_headers, as: :json,
           params: { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre",
                     capacity: 3, min_students: 2, title: TITLE, description: "Grips, rallying and serving.", listed: true,
                     rates: [ { students: 2, hourly_rate_cents: FOR_TWO_CENTS }, { students: 3, hourly_rate_cents: FOR_THREE_CENTS } ] }
      assert_response :created, "Daniel couldn't make the class: #{response.body}"
      GroupClass.find(response.parsed_body.dig("group_class", "id"))
    end
  end

  def path(group_class) = "/g/#{group_class.shared_code}"

  # A signed-in parent joins the class on its page, as the "Join the class" button does, for herself or the
  # named children; the notices go out as the jobs run in production.
  def join(user, group_class, at:, **who)
    travel_to(t(at)) do
      sign_in_as(user, path(group_class))
      perform_enqueued_jobs { post "#{path(group_class)}/join", params: who }
      assert_redirected_to path(group_class)
    end
  end

  # A signed-in parent joins the waiting list on the class's page, picking how to wait: "automatic" (Join
  # automatically) or "tell_me" (Tell me when there's a place).
  def join_the_list(user, group_class, at:, way: "automatic")
    travel_to(t(at)) do
      sign_in_as(user, path(group_class))
      perform_enqueued_jobs { post "#{path(group_class)}/wait", params: { myself: "1", way: way } }
      assert_redirected_to path(group_class)
    end
  end

  # Lisa (with a card saved already), Marcus and Priya take the three places on Sat 12 Dec, 9:00, 9:10 and 9:20 am.
  def full_class(daniel_headers)
    give_card(lisa)
    group_class = daniel_makes_the_class(daniel_headers)
    join(:lisa, group_class, at: "2026-12-12 09:00", child_names: [ "Chloe" ])
    join(:marcus, group_class, at: "2026-12-12 09:10", myself: "1")
    join(:priya, group_class, at: "2026-12-12 09:20", myself: "1")
    group_class
  end

  # Marcus gives up his place on the class's page (free before Tue 15 Dec, 8 am). The jobs that go with it run as
  # production runs them: the pushes at once, the place given by the next run of GiveClassPlacesJob (:08 here),
  # the email that waits 5 minutes for a push left out once the phone took it.
  def marcus_leaves_and_the_place_is_given(group_class, at:)
    leave_at = t(at)
    travel_to(leave_at) do
      sign_in_as(:marcus, path(group_class))
      perform_enqueued_jobs(only: PushJob) do
        post "#{path(group_class)}/leave", params: { learner_id: Learner.find_by!(user: users(:marcus)).id, scope: "this_class" }
      end
      follow_redirect!
      page_says "The place is cancelled. Daniel has been told."
    end
    travel_to(leave_at + 5.minutes) { ClassPaymentsJob.perform_now }
    travel_to(leave_at + 8.minutes) { perform_enqueued_jobs(only: PushJob) { GiveClassPlacesJob.perform_now } }
    travel_to(leave_at + 13.minutes) { perform_enqueued_jobs(only: UrgentEmailJob) }
  end

  test "Daniel makes a class and Lisa joins Chloe: held at once, Daniel is told, and the class runs and is charged" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = daniel_makes_the_class(daniel_headers)
        ActionMailer::Base.deliveries.clear

        # 1. Sat 12 Dec, 9:00 am: Lisa signs in, adds a card, finds the class on Daniel's page and opens it. The
        # page says what it holds on her card and what she pays.
        travel_to(t("2026-12-12 09:00")) do
          sign_in_as(:lisa, PAGE)
          post "/account/card/setup", as: :json
          intent = response.parsed_body.fetch("intent_id")
          fake.complete_setup(intent)
          post "/account/card", params: { intent_id: intent }, as: :json
          assert_response :ok
          get PAGE
          page_says "#{TITLE} Kallang Tennis Centre"
          page_says "Each student pays S$60 with 2 in the class or S$50 with 3."
          get path(group_class)
          assert_response :ok
          page_says "We hold S$60 on your card for each student now."
          assert_empty fake.held, "something was held before Lisa joined"
        end

        # 2. She joins Chloe. The class is within 6 days, so the most it could cost is held at once.
        join(:lisa, group_class, at: "2026-12-12 09:05", child_names: [ "Chloe" ])
        travel_to(t("2026-12-12 09:06")) do
          get path(group_class)
          page_says "Your place is booked"
          page_says "Daniel has been told. Chloe is in #{TITLE} on Wed 16 Dec, 8:00 am."
          assert_equal [ HOLD_CENTS ], fake.held.map(&:last), "Lisa's card wasn't held once for the most the place could cost"
        end

        # 3. Daniel is told, in his phone and his list, and sees Chloe in the class with Lisa paying.
        told = [ "Class joined", "Chloe joined #{TITLE} on Wed 16 Dec, 8:00 am. 1 of 3 places taken.", "/classes/#{group_class.id}" ]
        travel_to(t("2026-12-12 09:10")) do
          assert_equal [ told ], pushed(push, users(:daniel))
          assert_includes notices(daniel_headers), told.first(2) + [ "coach" ]
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal "1 of 3 joined", response.parsed_body.dig("group_class", "joined_line")
          assert_equal [ [ "Chloe", "Lisa Moh" ] ],
                       response.parsed_body.dig("group_class", "students").map { _1.values_at("learner_name", "payer_name") }
        end

        # 4. Marcus joins too, so the class has the two it needs; Daniel is told again.
        join(:marcus, group_class, at: "2026-12-12 12:00", myself: "1")
        assert_equal 2, group_class.reload.joined
        assert_equal [ HOLD_CENTS, HOLD_CENTS ], fake.held.map(&:last)
        assert_equal [ told, [ "Class joined", "Marcus joined #{TITLE} on Wed 16 Dec, 8:00 am. 2 of 3 places taken.", "/classes/#{group_class.id}" ] ],
                     pushed(push, users(:daniel))

        # 5. Tue 15 Dec, 8 pm: the check for too few students leaves a class with two in it open, and
        # nobody is told it is cancelled.
        travel_to(t("2026-12-15 20:00")) { CancelSmallClassesJob.perform_now }
        assert_equal "open", group_class.reload.status
        assert_equal 2, pushed(push, users(:daniel)).size, "Daniel was told something about a class that goes ahead"

        # 6. Wed 16 Dec, 9:05 am, after the class: each of the two is charged the price for two, from their hold.
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ FOR_TWO_CENTS, FOR_TWO_CENTS ], fake.captured.map(&:last), "each student wasn't charged the price for two once"
        assert_empty fake.held, "a hold was left on a student's card after the class"

        # 7. Daniel's wallet shows what the two paid him, under the class and the student, and it is his to
        # withdraw 48 hours after the class ends.
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ [ "#{TITLE}, Chloe", DANIEL_GETS_FOR_TWO_CENTS, "2026-12-18" ],
                         [ "#{TITLE}, Marcus Tan", DANIEL_GETS_FOR_TWO_CENTS, "2026-12-18" ] ],
                       rows.map { _1.values_at("title", "amount_cents", "available_on") }.sort, "Daniel's wallet: #{rows.inspect}"
        end
        before = travel_to(t("2026-12-18 08:59")) { wallet(daniel_headers) }
        after = travel_to(t("2026-12-18 09:01")) { wallet(daniel_headers) }
        assert_equal DANIEL_GETS_FOR_TWO_CENTS * 2, after["available_cents"] - before["available_cents"]
        assert_empty ActionMailer::Base.deliveries, "joining a class sent an email (spec: nobody is emailed)"
      end
    end
  end

  test "the class is full: Nina is turned away and waits with nothing held, Marcus gives up his place free, and Nina is in" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        sarah_learner = Learner.find_by!(user: users(:sarah_koh))
        assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last)
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Sat 12 Dec, 10:00 am: Nina opens the full class. It says so, nobody is on the list yet, and
        # how the list works. Joining the class is refused, with the reason.
        travel_to(t("2026-12-12 10:00")) do
          sign_in_as(:nina, path(group_class))
          get PAGE
          page_says "Full. You can join the waiting list."
          get path(group_class)
          page_says "This class is full"
          page_says "Every place has been taken. Nobody is on the waiting list yet."
          page_says "How do you want to wait?"
          page_says "Join automaticallyWhen a place opens and you're first in line, you're in the class straight away and it's " \
                    "charged to your card like any class. We'll tell you when it happens."
          page_says "Tell me when there's a placeYou aren't in the class until you take the place. Everyone who chose this " \
                    "is told at once, and the first to take it gets it."
          page_says "Joining automatically stops 3 hours before the class, so nobody is charged for a class they can't get to."
          page_says "You can change how you wait, or leave the list, at any time."
          page_says "Nothing is held on your card until you have a place."
          post "#{path(group_class)}/join", params: { myself: "1" }
          follow_redirect!
          page_says "There aren't enough places left for everyone you added."
          assert_equal 3, group_class.reload.joined
        end

        # 2. Ravi has no saved card, so he can't join automatically, and a try without picking a way is turned
        # back. Nina joins the list to join automatically, then Alex, then Sarah. Each sees where they stand.
        # Nothing is held on any of their cards.
        travel_to(t("2026-12-12 10:03")) do
          sign_in_as(:ravi_nair, path(group_class))
          get path(group_class)
          page_says "Join automatically needs a saved card. Nothing is taken when you add it. Add a card"
          post "#{path(group_class)}/wait", params: { myself: "1", way: "automatic" }
          follow_redirect!
          page_says "Joining automatically needs a saved card. Add a card, then choose it again."
          post "#{path(group_class)}/wait", params: { myself: "1" }
          follow_redirect!
          page_says "Choose how you want to wait: join automatically, or be told when there's a place."
          assert_not GroupClassWait.exists?(payer: users(:ravi_nair)), "someone with no saved card is in line to join automatically"
        end
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        travel_to(t("2026-12-12 10:06")) do
          get path(group_class)
          page_says "You're on the waiting list"
          page_says "You join automatically when a place opens. You're next in line."
        end
        join_the_list(:alex, group_class, at: "2026-12-12 10:10")
        join_the_list(:sarah_koh, group_class, at: "2026-12-12 10:15")
        travel_to(t("2026-12-12 10:16")) do
          get path(group_class)
          page_says "You join automatically when a place opens. 2 people are ahead of you."
          assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last), "a card was held for someone who has no place"
          assert_empty fake.captured

          # Daniel sees the list in order with how each of them waits, and the words that say how it gives places.
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal [ [ "Nina Park", "Joins automatically" ], [ "Alex Tan", "Joins automatically" ], [ "Sarah Koh", "Joins automatically" ] ],
                       response.parsed_body.dig("group_class", "waiting_list").map { _1.values_at("learner_name", "way_line") }
          assert_equal "When a place opens, the first in line who joins automatically gets it, until 3 hours before the class. " \
                       "Otherwise everyone on the list is told, and the first to take it gets it.",
                       response.parsed_body.dig("group_class", "waiting_line")
        end

        # 3. Sarah changes her mind in the app: the student API takes her off the list, and the line closes up.
        travel_to(t("2026-12-12 10:30")) do
          post "/api/v1/student/group_classes/#{group_class.id}/stop_waiting", headers: auth(:sarah_koh), as: :json,
                                                                                params: { learner_id: sarah_learner.id }
          assert_response :ok, "Sarah couldn't leave the list: #{response.body}"
          assert_equal "The place in line is given up.", response.parsed_body["notice"]
          get "/api/v1/student/group_classes/#{group_class.id}", headers: auth(:sarah_koh)
          assert_response :not_found, "Sarah can still read a class she has no place or place in line in"
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal [ "Nina Park", "Alex Tan" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
        end
        push.sent.clear

        # 4. Sat 12 Dec, 11:00 am: Marcus gives up his place, free. The next run of the job that gives places (11:08)
        # puts in Nina, the first in line, whose card is held for the most the place could cost, and not Alex.
        marcus_leaves_and_the_place_is_given(group_class, at: "2026-12-12 11:00")
        assert_equal [ "Chloe", "Nina Park", "Priya Lim" ], group_class.places.confirmed.includes(:learner).map { _1.learner.name }.sort
        assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last), "Marcus's hold wasn't let go, or Nina's wasn't taken"

        # 5. Nina is told, in her phone and her list, and can see she is in; Alex is still in line, next.
        travel_to(t("2026-12-12 11:15")) do
          told = [ "You're in the class on Wed 16 Dec",
                   "A place opened, so you're in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. It's charged to your card like any class, " \
                   "when the class ends: S$60 at most. If it doesn't suit any more, cancel it on the class's page. " \
                   "That's free until Tue 15 Dec, 8:00 am." ]
          assert_equal [ told + [ "https://hicoach.app/g/#{group_class.shared_code}" ] ], pushed(push, users(:nina))
          assert_includes notices(auth(:nina)), told + [ "student" ]
          sign_in_as(:nina, path(group_class))
          get path(group_class)
          page_says "Your place is booked"
          sign_in_as(:alex, path(group_class))
          get path(group_class)
          page_says "You're on the waiting list"
          page_says "You join automatically when a place opens. You're next in line."

          # 6. Daniel is told Marcus's place is cancelled, then that Nina got a place from the list; his class is full again.
          assert_equal [ [ "Class place cancelled", "Marcus's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled.", "/classes/#{group_class.id}" ],
                         [ "Class joined", "Nina got a place in #{TITLE} on Wed 16 Dec, 8:00 am from the waiting list. 3 of 3 places taken.",
                           "/classes/#{group_class.id}" ] ],
                       pushed(push, users(:daniel))
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal %w[Chloe Nina\ Park Priya\ Lim], response.parsed_body.dig("group_class", "students").pluck("learner_name").sort
          assert_equal [ "Alex Tan" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
        end

        # 7. Wed 16 Dec, 9:05 am: the class ran with three. Lisa, Priya and Nina are each charged the price for
        # three; Marcus and Alex are charged nothing, and Alex never had a card held.
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ FOR_THREE_CENTS ] * 3, fake.captured.map(&:last)
        assert_not CardPayment.exists?(payer: users(:alex)), "Alex was held or charged without a place"
        assert_empty fake.held
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ "#{TITLE}, Chloe", "#{TITLE}, Nina Park", "#{TITLE}, Priya Lim" ], rows.pluck("title").sort
          assert_equal [ DANIEL_GETS_FOR_THREE_CENTS ] * 3, rows.pluck("amount_cents")
        end
        assert Notification.find_by!(user: users(:nina), kind: "class_place_given").email_skipped_at, "Nina's email wasn't left out after her phone took the push"
        assert_empty ActionMailer::Base.deliveries, "a place from the waiting list sent an email to someone whose phone was told"
      end
    end
  end

  test "Chloe gives up her place late, after joining automatically has stopped: both in line are told, Alex takes it first and Lisa pays nothing" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        join_the_list(:alex, group_class, at: "2026-12-12 10:10", way: "tell_me")
        assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last)
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Wed 16 Dec, 6:30 am, an hour and a half before the class and after free cancelling ended: Lisa
        # opens Chloe's place. The page says what giving it up costs, and she gives it up.
        travel_to(t("2026-12-16 06:30")) do
          sign_in_as(:lisa, path(group_class))
          get path(group_class)
          page_says "It's less than 24 hours before the class, so you pay S$50 for the place."
          perform_enqueued_jobs(only: PushJob) do
            post "#{path(group_class)}/leave", params: { learner_id: chloe.id, scope: "this_class" }
          end
          follow_redirect!
          page_says "The place is cancelled. Daniel has been told."
          page_says "Chloe cancelled after free cancellation ended, so you pay S$50 for the place. If someone else takes it, you pay nothing."
        end

        # 2. Lisa and Daniel are told. Daniel is asked what the other two pay, with what each answer means.
        late = [ "Class place cancelled late",
                 "Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am was cancelled after free cancellation ended, so you pay S$50 for it. " \
                 "If someone else takes it, you pay nothing.", "/my/classes/#{group_class.id}" ]
        travel_to(t("2026-12-16 06:31")) do
          assert_equal [ late ], pushed(push, lisa)
          left = [ "Class place cancelled", "Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled. Chloe cancelled late, and Lisa pays S$50.",
                   "/classes/#{group_class.id}" ]
          assert_equal [ left ], pushed(push, users(:daniel))
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          ask = response.parsed_body.dig("group_class", "late_cancels").sole
          assert_equal [ "Chloe cancelled late, and Lisa pays S$50.", "What do the other 2 students pay?" ], ask.values_at("line", "question")
          assert_equal [ "S$50 each, as if Chloe came", "S$60 each, the rate for 2" ], ask["choices"].pluck("label")
        end

        # 3. Joining automatically stopped at 5 am, 3 hours before the class: the job that gives places at 6:38
        # gives none, so Nina, first in line to join automatically, isn't charged for a class she may not get to.
        # She and Alex, who asked to be told, are both told a place is open. Nothing more is held.
        travel_to(t("2026-12-16 06:38")) { perform_enqueued_jobs(only: PushJob) { GiveClassPlacesJob.perform_now } }
        assert_equal 2, group_class.reload.joined, "a place was given automatically inside the last 3 hours"
        assert_equal %w[waiting waiting], GroupClassWait.where(group_class: group_class).order(:created_at).pluck(:status)
        assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last)
        open = [ "A place has opened in the class on Wed 16 Dec",
                 "A place has opened in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. The first to take it gets it, so it may be gone " \
                 "when you look. Take it on the class's page.", "https://hicoach.app/g/#{group_class.shared_code}" ]
        assert_equal [ [ open ], [ open ] ], [ pushed(push, users(:nina)), pushed(push, users(:alex)) ]
        travel_to(t("2026-12-16 06:39")) { perform_enqueued_jobs(only: PushJob) { GiveClassPlacesJob.perform_now } }
        assert_equal [ open ], pushed(push, users(:nina)), "Nina was told twice of the same place"
        travel_to(t("2026-12-16 06:44")) { perform_enqueued_jobs(only: UrgentEmailJob) }

        # 4. Alex, second in line, is first to take it, on the class's page, which says what cancelling now costs.
        # The place is his and his card is held; Chloe's place was taken, so Lisa pays nothing and is told, and
        # Daniel is no longer asked. Nina is a minute late: she is told it has gone, and is still in line.
        travel_to(t("2026-12-16 06:45")) do
          sign_in_as(:alex, path(group_class))
          get path(group_class)
          page_says "There's a place for you now. The first to take it gets it."
          page_says "It's less than 24 hours before the class, so if you take the place and then cancel, you pay for it."
          perform_enqueued_jobs(only: PushJob) do
            post "#{path(group_class)}/take", params: { learner_id: Learner.find_by!(user: users(:alex)).id }
          end
          follow_redirect!
          page_says "You have the place."
          page_says "Your place is booked"
          page_says "Daniel has been told. Alex Tan is in #{TITLE} on Wed 16 Dec, 8:00 am."
        end
        travel_to(t("2026-12-16 06:46")) do
          sign_in_as(:nina, path(group_class))
          post "#{path(group_class)}/take", params: { learner_id: Learner.find_by!(user: users(:nina)).id }
          follow_redirect!
          page_says "Someone else took the place first. You're still on the waiting list."
          page_says "Joining automatically has stopped, 3 hours before the class. We'll tell you if a place opens."
          assert_not CardPayment.exists?(payer: users(:nina)), "Nina's card was held for a place somebody else took"
        end
        taken = [ "Class place taken", "Someone else took Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am, so you pay nothing for it.", "/my/home" ]
        travel_to(t("2026-12-16 06:50")) do
          assert_equal [ late, taken ], pushed(push, lisa)
          assert_equal [ "Class joined", "Alex got a place in #{TITLE} on Wed 16 Dec, 8:00 am from the waiting list. 3 of 3 places taken.",
                         "/classes/#{group_class.id}" ],
                       pushed(push, users(:daniel)).last
          assert_equal [ open ], pushed(push, users(:alex)), "Alex was told again about the place he took himself"
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_empty response.parsed_body.dig("group_class", "late_cancels"), "Daniel is still asked about a place somebody took"
          assert_equal [ "Nina Park" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
          assert_equal [ HOLD_CENTS ] * 4, fake.held.map(&:last), "Alex's card wasn't held for the place he took"
        end

        # 5. The 6:55 run lets go of Lisa's hold: she is charged nothing. At 9:05 the three in the class pay the
        # price for three, Alex's hold included, and Daniel's wallet shows them and not Chloe.
        lisa_hold = fake.held.first.first
        travel_to(t("2026-12-16 06:55")) { ClassPaymentsJob.perform_now }
        assert_includes fake.released, lisa_hold, "Lisa's hold wasn't let go after someone took Chloe's place"
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ FOR_THREE_CENTS ] * 3, fake.captured.map(&:last)
        assert_not_includes fake.captured.map(&:first), lisa_hold, "Lisa's card was charged for a place somebody took"
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ "#{TITLE}, Alex Tan", "#{TITLE}, Marcus Tan", "#{TITLE}, Priya Lim" ], rows.pluck("title").sort
          assert_equal [ DANIEL_GETS_FOR_THREE_CENTS ] * 3, rows.pluck("amount_cents")
        end
        assert_empty ActionMailer::Base.deliveries, "a late cancellation, an open place or a place taken sent an email to someone whose phone was told"
      end
    end
  end

  test "Nina's card is declined when a place opens: she is told and comes off the list, and the place goes to Alex" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        join_the_list(:alex, group_class, at: "2026-12-12 10:10")
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # Nina's bank says no to a hold; every other card is held.
        nina_customer = users(:nina).airwallex_customer_id
        fake.define_singleton_method(:confirm_hold) do |intent_id, customer_id:, consent_id:|
          next Payments::Hold.new(status: "declined", failure_code: "do_not_honor") if customer_id == nina_customer

          super(intent_id, customer_id: customer_id, consent_id: consent_id)
        end

        # Sat 12 Dec, 11:00 am: Marcus gives up his place, free. At 11:08 Nina is tried first, then Alex.
        marcus_leaves_and_the_place_is_given(group_class, at: "2026-12-12 11:00")

        # Nina is told why, and where to check her card; Alex is in the class and told; Daniel is told that
        # Marcus left and then that Alex got a place from the list.
        travel_to(t("2026-12-12 11:15")) do
          assert_equal [ [ "Your place in the class on Wed 16 Dec went to the next in line",
                           "A place opened in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. Your card was declined, so it went to the next in line. " \
                           "Nothing was charged. You're off the waiting list now. Check your card, then join the list again.",
                           "https://hicoach.app/account/card?return_to=/g/#{group_class.shared_code}" ] ],
                       pushed(push, users(:nina))
          assert_equal [ [ "You're in the class on Wed 16 Dec",
                           "A place opened, so you're in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. It's charged to your card like any class, " \
                           "when the class ends: S$60 at most. If it doesn't suit any more, cancel it on the class's page. " \
                           "That's free until Tue 15 Dec, 8:00 am.", "https://hicoach.app/g/#{group_class.shared_code}" ] ],
                       pushed(push, users(:alex))
          assert_equal [ [ "Class place cancelled", "Marcus's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled.", "/classes/#{group_class.id}" ],
                         [ "Class joined", "Alex got a place in #{TITLE} on Wed 16 Dec, 8:00 am from the waiting list. 3 of 3 places taken.",
                           "/classes/#{group_class.id}" ] ],
                       pushed(push, users(:daniel))
          assert_equal({ "Nina Park" => "missed", "Alex Tan" => "given" },
                       GroupClassWait.where(group_class: group_class).includes(:learner).to_h { [ _1.learner.name, _1.status ] })
          assert_equal [ "Alex Tan", "Chloe", "Priya Lim" ], group_class.places.confirmed.includes(:learner).map { _1.learner.name }.sort
          sign_in_as(:nina, path(group_class))
          get path(group_class)
          page_says "This class is full"
          assert_equal [ HOLD_CENTS ] * 3, fake.held.map(&:last), "Marcus's hold wasn't let go, or Alex's wasn't taken"
          assert_equal 1, CardPayment.where(payer: users(:alex)).count
          assert_not CardPayment.where(payer: users(:nina), status: %w[held charged]).exists?, "something was held or charged on Nina's declined card"
          assert_empty fake.captured
        end
        assert Notification.find_by!(user: users(:nina), kind: "class_place_missed").email_skipped_at, "Nina's email wasn't left out after her phone took the push"
        assert_empty ActionMailer::Base.deliveries, "Nina's phone took the push but she was emailed as well"
      end
    end
  end

  test "a place given from the list can be given up free for an hour, even after free cancelling has ended" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        nina_learner = Learner.find_by!(user: users(:nina))
        push.sent.clear

        # Tue 15 Dec, 2:00 pm, after free cancelling ended at 8 am: Marcus gives up his place (late) and the place
        # goes to Nina at the 2:08 pm run, who is told she can cancel it free until 3:08 pm.
        marcus_leaves_and_the_place_is_given(group_class, at: "2026-12-15 14:00")
        travel_to(t("2026-12-15 14:15")) do
          assert_equal [ [ "You're in the class on Wed 16 Dec",
                           "A place opened, so you're in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. It's charged to your card like any class, " \
                           "when the class ends: S$60 at most. If it doesn't suit any more, cancel it on the class's page. " \
                           "That's free until Tue 15 Dec, 3:08 pm.", "https://hicoach.app/g/#{group_class.shared_code}" ] ],
                       pushed(push, users(:nina))
          sign_in_as(:nina, path(group_class))
          get path(group_class)
          page_says "Your place came from the waiting list, so you can cancel it for free until Tue 15 Dec, 3:08 pm."
        end

        # At 2:30 pm she gives it up: nothing is charged, and nobody is told she cancelled late.
        travel_to(t("2026-12-15 14:30")) do
          perform_enqueued_jobs(only: PushJob) do
            post "#{path(group_class)}/leave", params: { learner_id: nina_learner.id, scope: "this_class" }
          end
          follow_redirect!
          page_says "The place is cancelled. Daniel has been told."
          assert_equal [ "Class place cancelled", "Nina's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled.", "/classes/#{group_class.id}" ],
                       pushed(push, users(:daniel)).last
          assert_nil GroupClassPlace.find_by!(group_class: group_class, learner: nina_learner).late_charge_cents
        end
        travel_to(t("2026-12-15 14:35")) { ClassPaymentsJob.perform_now }
        assert_not_includes fake.held.map(&:first), CardPayment.find_by!(payer: users(:nina)).intent_id, "Nina's hold wasn't let go"
        assert_empty fake.captured
      end
    end
  end
end
