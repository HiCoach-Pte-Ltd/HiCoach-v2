require "test_helper"

# Chloe's group class, across the sides people use: Daniel makes the class in the coach app, Lisa and the other
# parents join on hicoach.app (the class's link page), and the student API reads and leaves the waiting list. Each
# step checks what that person sees or is sent. The phones' notices go to Push::Fake and the cards to the fake
# gateway, so nothing leaves the test.
#
# 1. Daniel makes a class, Lisa joins Chloe with a card held at once, Daniel is told and sees Chloe, a second
#    student joins, the class runs and each is charged the price for two, and Daniel's wallet shows it.
# 2. The class fills up. A parent who tries to join is turned away and joins the waiting list instead, with
#    nothing held on her card. A place is given up free: the first in line is in the class at once with her card
#    held, and she and Daniel are told. The one behind stays in line and is never charged.
# 3. Chloe gives her place up late, after the waiting list has closed. The next student to join takes the place, so
#    Lisa pays nothing for it and is told.
# 4. Nina's card is declined when a place opens: she is told why and comes off the list, and nothing is charged.
#
# Money is never worked out here: what is held, charged and earned comes from the class's own price
# (GroupClasses::Price) and Fees.
#
# Spec gap (reported, not tested): the spec of 11 Dec 2026 gives the waiting list two choices, "Join automatically"
# and "Tell me when there's a place". The code has the single list "as built on 11 Dec 2026" (roadmap, "Not
# started"), where the first in line is put in the class at once. These tests cover that list.
class GroupClassStoryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  PAGE = "/daniel-reyes".freeze
  TITLE = "Beginners' clinic".freeze

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  # Daniel teaches tennis at S$80 an hour, with a 24-hour free cancellation, and Chloe (Lisa's daughter) is
  # already his student. The other parents have a card saved and a phone that takes notices; their sign-in is the
  # fixtures' password. Lisa adds her card herself in the first story.
  setup do
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    daniel.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: chloe, joined_on: Date.new(2026, 9, 1))
    %i[marcus priya nina alex sarah_koh].each do |name|
      give_card(users(name))
      users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    end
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
                     rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 } ] }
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

  def join_the_list(user, group_class, at:)
    travel_to(t(at)) do
      sign_in_as(user, path(group_class))
      perform_enqueued_jobs { post "#{path(group_class)}/wait", params: { myself: "1" } }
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

  def give_lisa_a_card(fake)
    post "/account/card/setup", as: :json
    intent = response.parsed_body.fetch("intent_id")
    fake.complete_setup(intent)
    post "/account/card", params: { intent_id: intent }, as: :json
    assert_response :ok
  end

  test "Daniel makes a class and Lisa joins Chloe: held at once, Daniel is told, and the class runs and is charged" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = daniel_makes_the_class(daniel_headers)
        most_cents = GroupClasses::Price.most_cents(group_class)
        for_two_cents = GroupClasses::Price.cents(group_class, 2)
        ActionMailer::Base.deliveries.clear

        # 1. Sat 12 Dec, 9:00 am: Lisa signs in, adds a card, finds the class on Daniel's page and opens it. The
        # page says what it holds on her card and what she pays.
        travel_to(t("2026-12-12 09:00")) do
          sign_in_as(:lisa, PAGE)
          give_lisa_a_card(fake)
          get PAGE
          page_says "#{TITLE} Kallang Tennis Centre"
          page_says "Each student pays #{Copy.money(for_two_cents)} with 2 in the class or #{Copy.money(GroupClasses::Price.cents(group_class, 3))} with 3."
          get path(group_class)
          assert_response :ok
          page_says "We hold #{Copy.money(most_cents)} on your card for each student now."
          assert_empty fake.held, "something was held before Lisa joined"
        end

        # 2. She joins Chloe. The class is within 6 days, so the most it could cost is held at once.
        join(:lisa, group_class, at: "2026-12-12 09:05", child_names: [ "Chloe" ])
        travel_to(t("2026-12-12 09:06")) do
          get path(group_class)
          page_says "Your place is booked"
          page_says "Daniel has been told. Chloe is in #{TITLE} on Wed 16 Dec, 8:00 am."
          assert_equal [ most_cents ], fake.held.map(&:last), "Lisa's card wasn't held once for the most the place could cost"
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
        assert_equal [ most_cents, most_cents ], fake.held.map(&:last)
        assert_equal [ told, [ "Class joined", "Marcus joined #{TITLE} on Wed 16 Dec, 8:00 am. 2 of 3 places taken.", "/classes/#{group_class.id}" ] ],
                     pushed(push, users(:daniel))

        # 5. Tue 15 Dec, 8 pm: the check for too few students leaves a class with two in it open, and
        # nobody is told it is cancelled.
        travel_to(t("2026-12-15 20:00")) { CancelSmallClassesJob.perform_now }
        assert_equal "open", group_class.reload.status
        assert_equal 2, pushed(push, users(:daniel)).size, "Daniel was told something about a class that goes ahead"

        # 6. Wed 16 Dec, 9:05 am, after the class: each of the two is charged the price for two, from their hold.
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ for_two_cents, for_two_cents ], fake.captured.map(&:last), "each student wasn't charged the price for two once"
        assert_empty fake.held, "a hold was left on a student's card after the class"
        # 7. Daniel's wallet shows what the two paid him, under the class and the student, and it is his to
        # withdraw 48 hours after the class ends.
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ [ "#{TITLE}, Chloe", Fees.coach_receives_cents(for_two_cents), "2026-12-18" ],
                         [ "#{TITLE}, Marcus Tan", Fees.coach_receives_cents(for_two_cents), "2026-12-18" ] ],
                       rows.map { _1.values_at("title", "amount_cents", "available_on") }.sort, "Daniel's wallet: #{rows.inspect}"
        end
        before = travel_to(t("2026-12-18 08:59")) { wallet(daniel_headers) }
        after = travel_to(t("2026-12-18 09:01")) { wallet(daniel_headers) }
        assert_equal Fees.coach_receives_cents(for_two_cents) * 2, after["available_cents"] - before["available_cents"]
        assert_empty ActionMailer::Base.deliveries, "joining a class sent an email (spec: nobody is emailed)"
      end
    end
  end

  test "the class is full: Nina is turned away and waits with nothing held, Marcus gives up his place free, and Nina is in" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        hold_cents = GroupClasses::Price.most_cents(group_class)
        for_three_cents = GroupClasses::Price.cents(group_class, 3)
        marcus_learner = Learner.find_by!(user: users(:marcus))
        nina_learner = Learner.find_by!(user: users(:nina))
        alex_learner = Learner.find_by!(user: users(:alex))
        sarah_learner = Learner.find_by!(user: users(:sarah_koh))
        assert_equal [ hold_cents ] * 3, fake.held.map(&:last)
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
          page_says "If a place opens and you're next, you're in the class straight away and it's charged to your card like any class. " \
                                     "We'll tell you when it happens. You can leave the list at any time."
          page_says "Places are given until 2 hours before the class."
          page_says "Nothing is held on your card until you have a place."
          post "#{path(group_class)}/join", params: { myself: "1" }
          follow_redirect!
          page_says "There aren't enough places left for everyone you added."
          assert_equal 3, group_class.reload.joined
        end

        # 2. Nina joins the waiting list, then Alex, then Sarah. Each sees where they stand. Nothing is held
        # on any of their cards.
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        travel_to(t("2026-12-12 10:06")) do
          get path(group_class)
          page_says "You're on the waiting list"
          page_says "You're told when a place opens. You're next in line."
        end
        join_the_list(:alex, group_class, at: "2026-12-12 10:10")
        join_the_list(:sarah_koh, group_class, at: "2026-12-12 10:15")
        travel_to(t("2026-12-12 10:16")) do
          get path(group_class)
          page_says "2 people are ahead of you."
          assert_equal [ hold_cents ] * 3, fake.held.map(&:last), "a card was held for someone who has no place"
          assert_empty fake.captured

          # Daniel sees the list in order, and the words that say how it gives places.
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal [ "Nina Park", "Alex Tan", "Sarah Koh" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
          assert_equal "When a place opens, the first in line gets it, until 2 hours before the class.", response.parsed_body.dig("group_class", "waiting_line")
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

        # 4. Sat 12 Dec, 11:00 am: Marcus gives up his place, free. The place is given at once, as production's
        # job does when a place opens: to Nina, the first in line, whose card is held for the most the place
        # could cost, and not to Alex.
        travel_to(t("2026-12-12 11:00")) do
          sign_in_as(:marcus, path(group_class))
          perform_enqueued_jobs(only: [ GiveClassPlacesJob, PushJob ]) do
            post "#{path(group_class)}/leave", params: { learner_id: marcus_learner.id, scope: "this_class" }
          end
          follow_redirect!
          page_says "The place is cancelled. Daniel has been told."
        end
        # Nina's phone took the push, so the email that waits 5 minutes for it is left out.
        travel_to(t("2026-12-12 11:05")) do
          perform_enqueued_jobs(only: UrgentEmailJob)
          ClassPaymentsJob.perform_now
        end
        travel_to(t("2026-12-12 11:08")) { GiveClassPlacesJob.perform_now }
        assert_equal [ "Chloe", "Nina Park", "Priya Lim" ], group_class.places.confirmed.includes(:learner).map { _1.learner.name }.sort
        assert_equal [ hold_cents ] * 3, fake.held.map(&:last), "Marcus's hold wasn't let go, or Nina's wasn't taken"
        assert_equal 1, fake.released.size, "Marcus's hold wasn't let go"

        # 5. Nina is told, in her phone and her list, and can see she is in; Alex is still in line, next.
        travel_to(t("2026-12-12 11:10")) do
          told = [ "You're in the class on Wed 16 Dec",
                   "A place opened, so you're in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. It's charged to your card like any class, " \
                   "when the class ends: #{Copy.money(hold_cents)} at most. If it doesn't suit any more, cancel it on the class's page. " \
                   "That's free until Tue 15 Dec, 8:00 am." ]
          assert_equal [ told + [ "https://hicoach.app/g/#{group_class.shared_code}" ] ], pushed(push, users(:nina))
          assert_includes notices(auth(:nina)), told + [ "student" ]
          sign_in_as(:nina, path(group_class))
          get path(group_class)
          page_says "Your place is booked"
          sign_in_as(:alex, path(group_class))
          get path(group_class)
          page_says "You're on the waiting list"
          page_says "You're told when a place opens. You're next in line."
        end

        # 6. Daniel is told Marcus's place is cancelled, and that Nina got a place from the list; his class is full again.
        travel_to(t("2026-12-12 11:15")) do
          assert_equal [ [ "Class place cancelled", "Marcus's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled.", "/classes/#{group_class.id}" ],
                         [ "Class joined", "Nina got a place in #{TITLE} on Wed 16 Dec, 8:00 am from the waiting list. 3 of 3 places taken.",
                           "/classes/#{group_class.id}" ] ].sort,
                       pushed(push, users(:daniel)).sort, "Daniel wasn't told once of each (in whichever order the jobs sent them)"
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_equal %w[Chloe Nina\ Park Priya\ Lim], response.parsed_body.dig("group_class", "students").pluck("learner_name").sort
          assert_equal [ "Alex Tan" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
        end

        # 7. Wed 16 Dec, 9:05 am: the class ran with three. Lisa, Priya and Nina are each charged the price for
        # three; Marcus and Alex are charged nothing, and Alex never had a card held.
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ for_three_cents ] * 3, fake.captured.map(&:last)
        assert_not CardPayment.exists?(payer: users(:alex)), "Alex was held or charged without a place"
        assert_empty fake.held
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ "#{TITLE}, Chloe", "#{TITLE}, Nina Park", "#{TITLE}, Priya Lim" ], rows.pluck("title").sort
          assert_equal [ Fees.coach_receives_cents(for_three_cents) ] * 3, rows.pluck("amount_cents")
        end
        assert Notification.find_by!(user: users(:nina), kind: "class_place_given").email_skipped_at, "Nina's email wasn't left out after her phone took the push"
        assert_empty ActionMailer::Base.deliveries, "a place from the waiting list sent an email to someone whose phone was told"
      end
    end
  end

  test "Chloe gives up her place late, after the list has closed: the next to join takes it and Lisa pays nothing" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        hold_cents = GroupClasses::Price.most_cents(group_class)
        for_three_cents = GroupClasses::Price.cents(group_class, 3)
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        join_the_list(:alex, group_class, at: "2026-12-12 10:10")
        assert_equal [ hold_cents ] * 3, fake.held.map(&:last)
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # 1. Wed 16 Dec, 6:30 am, an hour and a half before the class and after free cancelling ended: Lisa
        # opens Chloe's place. The page says what giving it up costs, and she gives it up.
        travel_to(t("2026-12-16 06:30")) do
          sign_in_as(:lisa, path(group_class))
          get path(group_class)
          page_says "It's less than 24 hours before the class, so you pay #{Copy.money(for_three_cents)} for the place."
          perform_enqueued_jobs do
            post "#{path(group_class)}/leave", params: { learner_id: chloe.id, scope: "this_class" }
          end
          follow_redirect!
          page_says "The place is cancelled. Daniel has been told."
          page_says "Chloe cancelled after free cancellation ended, so you pay #{Copy.money(for_three_cents)} for the place. If someone else takes it, you pay nothing."
        end

        # 2. Lisa and Daniel are told. Daniel is asked what the other two pay, with what each answer means.
        late = [ "Class place cancelled late",
                 "Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am was cancelled after free cancellation ended, so you pay #{Copy.money(for_three_cents)} for it. " \
                 "If someone else takes it, you pay nothing.", "/my/classes/#{group_class.id}" ]
        travel_to(t("2026-12-16 06:31")) do
          assert_equal [ late ], pushed(push, lisa)
          left = [ "Class place cancelled", "Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled. Chloe cancelled late, and Lisa pays #{Copy.money(for_three_cents)}.",
                   "/classes/#{group_class.id}" ]
          assert_equal [ left ], pushed(push, users(:daniel))
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          ask = response.parsed_body.dig("group_class", "late_cancels").sole
          assert_equal [ "Chloe cancelled late, and Lisa pays #{Copy.money(for_three_cents)}.", "What do the other 2 students pay?" ],
                       ask.values_at("line", "question")
          assert_equal [ "#{Copy.money(for_three_cents)} each, as if Chloe came", "#{Copy.money(GroupClasses::Price.cents(group_class, 2))} each, the rate for 2" ],
                       ask["choices"].pluck("label")
        end

        # 3. The list closed at 6 am (2 hours before): the job that gives places at 6:38 gives none, and Nina,
        # still first in line, can now join the class like anyone. Nothing more is held.
        travel_to(t("2026-12-16 06:38")) { GiveClassPlacesJob.perform_now }
        assert_equal 2, group_class.reload.joined, "a place was given from the list after it closed"
        assert_equal %w[waiting waiting], GroupClassWait.where(group_class: group_class).order(:created_at).pluck(:status)
        assert_equal [ hold_cents ] * 3, fake.held.map(&:last)

        # 4. Alex, second in line, is first to join. The place is his and his card is held; Chloe's place was
        # taken, so Lisa pays nothing and is told, and Daniel is no longer asked.
        join(:alex, group_class, at: "2026-12-16 06:45", myself: "1")
        taken = [ "Class place taken", "Someone else took Chloe's place in #{TITLE} on Wed 16 Dec, 8:00 am, so you pay nothing for it.", "/my/home" ]
        travel_to(t("2026-12-16 06:50")) do
          assert_equal [ late, taken ], pushed(push, lisa)
          assert_equal [ "Class joined", "Alex joined #{TITLE} on Wed 16 Dec, 8:00 am. 3 of 3 places taken.", "/classes/#{group_class.id}" ],
                       pushed(push, users(:daniel)).last
          get "/api/v1/coach/group_classes/#{group_class.id}", headers: daniel_headers
          assert_empty response.parsed_body.dig("group_class", "late_cancels"), "Daniel is still asked about a place somebody took"
          assert_equal [ "Nina Park" ], response.parsed_body.dig("group_class", "waiting_list").pluck("learner_name")
          assert_equal [ hold_cents ] * 4, fake.held.map(&:last), "Alex's card wasn't held for the place he took"
        end

        # 5. The 6:55 run lets go of Lisa's hold: she is charged nothing. At 9:05 the three in the class pay the
        # price for three, Alex's hold included, and Daniel's wallet shows them and not Chloe.
        lisa_hold = fake.held.first.first
        travel_to(t("2026-12-16 06:55")) { ClassPaymentsJob.perform_now }
        assert_includes fake.released, lisa_hold, "Lisa's hold wasn't let go after someone took Chloe's place"
        travel_to(t("2026-12-16 09:05")) { ClassPaymentsJob.perform_now }
        assert_equal [ for_three_cents ] * 3, fake.captured.map(&:last)
        assert_not_includes fake.captured.map(&:first), lisa_hold, "Lisa's card was charged for a place somebody took"
        assert_empty fake.held
        travel_to(t("2026-12-16 09:10")) do
          rows = wallet(daniel_headers)["earnings"].select { _1["dated_on"] == "2026-12-16" }
          assert_equal [ "#{TITLE}, Alex Tan", "#{TITLE}, Marcus Tan", "#{TITLE}, Priya Lim" ], rows.pluck("title").sort
          assert_equal [ Fees.coach_receives_cents(for_three_cents) ] * 3, rows.pluck("amount_cents")
        end
        assert_empty ActionMailer::Base.deliveries, "a late cancellation or a place taken sent an email (spec: nobody is emailed)"
      end
    end
  end

  test "Nina's card is declined when a place opens: she is told and comes off the list, and nothing is charged" do
    with_payments do |fake|
      with_push do |push|
        daniel_headers = auth(:daniel)
        group_class = full_class(daniel_headers)
        hold_cents = GroupClasses::Price.most_cents(group_class)
        marcus_learner = Learner.find_by!(user: users(:marcus))
        join_the_list(:nina, group_class, at: "2026-12-12 10:05")
        push.sent.clear
        ActionMailer::Base.deliveries.clear

        # Sat 12 Dec, 11:00 am: Marcus gives up his place, free, and Nina's bank says no to the hold.
        fake.decline_with = "do_not_honor"
        travel_to(t("2026-12-12 11:00")) do
          sign_in_as(:marcus, path(group_class))
          perform_enqueued_jobs(only: [ GiveClassPlacesJob, PushJob ]) do
            post "#{path(group_class)}/leave", params: { learner_id: marcus_learner.id, scope: "this_class" }
          end
        end
        fake.decline_with = nil

        travel_to(t("2026-12-12 11:05")) do
          perform_enqueued_jobs(only: UrgentEmailJob)
          ClassPaymentsJob.perform_now
        end

        # Nina is told why, and where to check her card; Daniel is told only that Marcus left. The place is
        # still open, so Nina's page lets her join it like anyone, and nothing is held for her.
        travel_to(t("2026-12-12 11:10")) do
          assert_equal [ [ "Your place in the class on Wed 16 Dec went to the next in line",
                           "A place opened in #{TITLE} with Daniel on Wed 16 Dec, 8:00 am. Your card was declined, so it went to the next in line. " \
                           "Nothing was charged. You're off the waiting list now. Check your card, then join the list again.",
                           "https://hicoach.app/account/card?return_to=/g/#{group_class.shared_code}" ] ],
                       pushed(push, users(:nina))
          assert_equal [ [ "Class place cancelled", "Marcus's place in #{TITLE} on Wed 16 Dec, 8:00 am is cancelled.", "/classes/#{group_class.id}" ] ],
                       pushed(push, users(:daniel))
          assert_equal %w[missed], GroupClassWait.where(group_class: group_class).pluck(:status)
          assert_equal 2, group_class.reload.joined
          sign_in_as(:nina, path(group_class))
          get path(group_class)
          page_says "Places 2 of 3 taken"
          page_says "Join the class"
          assert_equal [ hold_cents ] * 2, fake.held.map(&:last), "Marcus's hold wasn't let go, or something was held for Nina"
          assert_empty fake.captured
        end
        assert_empty ActionMailer::Base.deliveries, "Nina's phone took the push but she was emailed as well"
      end
    end
  end
end
