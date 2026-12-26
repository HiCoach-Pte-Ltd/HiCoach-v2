require "test_helper"
require_relative "../admin/admin_test_helper"

# Paying for a group class in a browser (spec, "Paying per class, the hold"): the class page says
# what is held, joining holds it, and the bank's approval finishes the joining.
class WebClassPaymentPagesTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def coach = coach_profiles(:daniel)
  def now = t("2026-12-12 08:45")
  def lisa = users(:lisa)
  def shown = CGI.unescapeHTML(response.body).squish

  setup do
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = make_class("2026-12-16T08:00:00+08:00")
  end

  def make_class(starts_at, **more)
    params = { starts_at: starts_at, duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2,
               title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ], **more }
    GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
  end

  def sign_in_lisa = post("/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: path })

  test "the page asks for a card, then says what is held, and joining holds it" do
    with_payments do |fake|
      travel_to(now) do
        sign_in_lisa
        get path
        assert_includes shown, "Add a card to join"
        assert_not_includes shown, "Who is joining?"
        post "#{path}/join", params: { myself: "1" }
        follow_redirect!
        assert_includes shown, "Add a card before you join."

        give_card(lisa)
        get path
        assert_includes shown, "Who is joining?"
        assert_includes shown, "Visa ending 4242"
        assert_includes shown, "We hold S$60 on your card for each student now. When the class ends you pay the price for the " \
                               "number of students in it, and the rest goes back to your card."

        post "#{path}/join", params: { myself: "1" }
        follow_redirect!
        assert_includes shown, "Your place is booked"
        assert_equal [ 6000 ], fake.held.map(&:last)
        assert_select ".web-chip", "Booked"
      end
      travel_to(t("2026-12-16 09:00")) do
        ClassPaymentsJob.perform_now
        sign_in_lisa
        get path
        assert_includes shown, "This class has ended"
        assert_select "a.web-head-back[href='/home/history']", "Lesson history"
        assert_includes shown, "S$60 charged to your card."
        assert_select ".web-chip", text: "Booked", count: 0
      end
    end
  end

  test "while HiCoach is closed nobody joins, and the page comes back with why and who was picked" do
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        sign_in_lisa
        pause = Pause.create!(reason: "A fault", started_at: Time.current)
        picked = { children: [ "Chloe" ], child_names: [ "Ben" ], child_birth_years: [ "2016" ] }
        assert_no_difference "GroupClassPlace.count" do
          %w[join wait].each do |press|
            post "#{path}/#{press}", params: { **picked, way: "tell" }
            assert_redirected_to path
            follow_redirect!
            assert_equal Paused::LINE, css_select("[role=alert]").sole.text.strip
            assert css_select("input[name='children[]'][value=Chloe]").sole.key?("checked")
            assert_not css_select("input[name=myself]").sole.key?("checked")
            assert_equal "Ben", css_select("input[name='child_names[]']").first["value"]
          end
        end
        assert_empty fake.held

        pause.update!(ended_at: Time.current)
        post "#{path}/join", params: { children: [ "Chloe" ] }
        follow_redirect!
        assert_includes shown, "Your place is booked"
      end
    end
  end

  test "a class more than 6 days away says when the money is held" do
    @class = make_class("2026-12-23T08:00:00+08:00")
    give_card(lisa)
    with_payments do
      travel_to(now) do
        sign_in_lisa
        get path
        assert_includes shown, "Nothing is taken now. We hold S$60 on your card for each student 6 days before the class."
      end
    end
  end

  test "a weekly class whose next week can't be cancelled free any more says so before joining" do
    make_monthly
    give_card(lisa)
    line = "It's less than 24 hours before the class on Wed 16 Dec, so if you join and then cancel that one, you pay for it."
    with_payments do
      { "2026-12-15 08:00" => false, "2026-12-15 08:01" => true }.each do |at, late|
        travel_to(t(at)) do
          sign_in_lisa
          get path
          assert_includes shown, "You can cancel a week for free until 24 hours before its class."
          assert_equal late, shown.include?(line), at
          next unless late

          post "#{path}/join", params: { myself: "1" }
          follow_redirect!
          assert_includes shown, "It's less than 24 hours before the class on Wed 16 Dec, so a place cancelled now is still paid for."
          assert_not_includes shown, "if you join and then cancel"
        end
      end
    end
  end

  test "a declined card is changed from beside the message, and who was picked is there again after it" do
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    with_payments do |fake|
      travel_to(now) do
        sign_in_lisa
        give_card(lisa)
        fake.decline_with = "card_declined"
        post "#{path}/join", params: { children: [ "Chloe" ] }
        follow_redirect!
        assert_select ".web-error[role=alert]", "Your card was declined, so nobody has joined. Change your card, then join again."
        change = css_select("a.web-button").find { _1.text == "Change your card" }["href"]
        assert_equal "/account/card?return_to=#{CGI.escape(path)}", change

        get change
        assert_select ".web-head-back[href=?]", path, text: "Back to the class"
        fake.decline_with = nil
        post "/account/card/setup", as: :json
        intent = response.parsed_body["intent_id"]
        fake.complete_setup(intent, last4: "1111")
        post "/account/card", params: { intent_id: intent, return_to: path }, as: :json
        get response.parsed_body["next"]
        assert_select ".web-notice[role=status]", "Your card is saved."
        assert_select "a", text: "Change your card", count: 0
        # Chloe alone, as it was sent: a tick on Lisa would book her a place too.
        assert_select "input[name='children[]'][value=Chloe][checked]"
        assert_select "input[name=myself]:not([checked])"
        assert_includes shown, "Visa ending 1111"

        post "#{path}/join", params: { children: [ "Chloe" ] }
        assert_equal [ "Chloe" ], @class.places.confirmed.map { _1.learner.name }
      end
    end
  end

  test "something owed is paid first, and who was picked for the class is there again after it" do
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    give_card(lisa)
    with_payments do
      travel_to(now) do
        sign_in_lisa
        lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
        UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        post "#{path}/join", params: { children: [ "Chloe" ] }
        assert_empty @class.places

        post "/account/card/pay", params: { return_to: path }
        follow_redirect!
        assert_select ".web-notice[role=status]", "S$80 paid. Thank you."
        get path
        assert_select "input[name='children[]'][value=Chloe][checked]"
        assert_select "input[name=myself]:not([checked])"
      end
    end
  end

  test "the bank's approval has its own page, and approving it joins the class" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      travel_to(now) do
        sign_in_lisa
        post "#{path}/join", params: { myself: "1", child_names: [ "Chloe" ] }
        page = URI(response.location)
        assert_match %r{\A/account/pay/class/}, page.path
        follow_redirect!
        assert_response :ok
        # The Ink band: the page's name, then the coach and the class under it.
        assert_select "header.web-head h1", "Approve your payment"
        assert_select "header.web-head .web-head-about", text: /Daniel Reyes\s*Beginners' clinic/
        assert_includes shown, "Once you have, S$60 is held on your card, not taken. It is the most this place can cost."
        all = "You have the places once you have approved them all. They aren't kept for you until then. " \
              "Approve them all by 9:00 am, or you don't get the places."
        assert_select "[role=alert]", text: all

        # Left without approving: the class's page says that it waits, and leads back to it.
        get path
        assert_includes shown, "Your bank wants you to approve the payment. #{all}"
        assert_select ".web-ask a[href^=?]", page.path, text: "Approve the payment"
        screen = Student::App::ClassScreen.new(@class.reload, lisa, now: now).call
        assert_equal [ "Your bank wants you to approve the payment. #{all}" ], screen[:approvals].pluck(:line)

        first = approve_on(fake, page.path)
        assert_equal 0, @class.joined
        get URI(first.fetch("next")).path
        assert_select "[role=alert]", text: all
        second = approve_on(fake, URI(first.fetch("next")).path)
        assert_equal({ "done" => true }, second)
        assert_equal 2, @class.joined

        get path
        assert_includes shown, "Your places are booked"
        assert_not_includes shown, "Your bank wants you"
      end
    end
  end

  test "joining alone with a bank that asks: the page says when they have the place" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      travel_to(now) do
        sign_in_lisa
        post "#{path}/join", params: { myself: "1" }
        follow_redirect!
        kept = "You have the place once you approve it. It isn't kept for you until then."
        assert_select "[role=alert]", text: "#{kept} Approve it by 9:00 am, or you don't get the place."

        # Past the time, until the next run of the job lets them go, approving still joins the class.
        travel 16.minutes
        get request.path
        assert_select "[role=alert]", text: kept
        approve_on(fake, request.path)
        assert_equal 1, @class.joined
      end
    end
  end

  test "joining minutes before the class: its start is the time to approve by, and the app says the same" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      travel_to(@class.starts_at - 5.minutes) do
        sign_in_lisa
        post "#{path}/join", params: { myself: "1" }
        follow_redirect!
        said = "You have the place once you approve it. It isn't kept for you until then. Approve it by 8:00 am, or you don't get the place."
        assert_select "[role=alert]", text: said
        assert_equal said, Student::App::PaymentScreen.find("class_places", request.path.split("/").last, lisa, now: Time.current).then { Student::App::PaymentScreen.new(_1).call[:deadline_line] }
      end
    end
  end

  test "the class cancelled while the bank's form is open: the page says the money is let go, not that it is held" do
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        GroupClasses::Join.new(@class, lisa, now: now, myself: true).call
        place = @class.places.sole
        place.card_payments.sole.update!(status: "released")
        sign_in_lisa
        post "/account/pay/class/#{place.id}/setup", as: :json
        intent = response.parsed_body.fetch("intent_id")
        GroupClasses::Close.call([ @class ], reason: "coach", now: now)
        fake.approve(intent)
        post "/account/pay/class/#{place.id}", params: { intent_id: intent }, as: :json
        assert_response :ok
        get path
        assert_includes shown, "Your class on Wed 16 Dec, 8:00 am isn't going ahead, so the S$60 your bank approved isn't taken."
        assert_not_includes shown, "is held on your card"

        ClassPaymentsJob.perform_now
        assert_includes fake.released, intent
      end
    end
  end

  # What the page's script does: starts the form, the bank approves, and HiCoach is told.
  test "pressed again before HiCoach heard that the bank approved: the class is joined with that payment" do
    give_card(lisa)
    with_payments do |fake|
      fake.needs_action = true
      travel_to(now) do
        sign_in_lisa
        post "#{path}/join", params: { myself: "1", child_names: [ "Chloe" ] }
        next_path = URI(response.location).path
        [ true, false ].each do |another|
          post "#{next_path}/setup", as: :json
          fake.approve(response.parsed_body.fetch("intent_id"))
          let_go = fake.released.dup
          post "#{next_path}/setup", as: :json
          assert_response :ok
          assert_equal [ true, another, let_go ], [ response.parsed_body["saved"], response.parsed_body.key?("next"), fake.released ]
          next_path = URI(response.parsed_body["next"]).path if another
        end
        assert_equal [ 2, [ 6000, 6000 ] ], [ @class.joined, fake.held.map(&:last) ]
      end
    end
  end

  def approve_on(fake, page_path)
    post "#{page_path}/setup", as: :json
    assert_response :ok
    intent = response.parsed_body.fetch("intent_id")
    fake.approve(intent)
    post page_path, params: { intent_id: intent }, as: :json
    assert_response :ok
    response.parsed_body
  end

  # A weekly class from Wed 16 Dec whose coach set S$180 a month, before monthly payments were taken out.
  def make_monthly
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true,
               location_name: "Kallang Tennis Centre", capacity: 4, min_students: 2, title: "Beginners' clinic",
               rates: [ { students: 2, hourly_rate_cents: 6000 }, { students: 3, hourly_rate_cents: 5000 },
                        { students: 4, hourly_rate_cents: 5500 } ] }
    GroupClass.where(id: @class.id).update_all(status: "cancelled")
    @class = GroupClasses::Create.new(coach, ActionController::Parameters.new(params), now: now).call
    @class.group_class_series.update!(monthly_price_cents: 18_000)
  end

  def path = "/g/#{(@class.group_class_series || @class).display_code}"

  # Spec, "Paying" (Joshua, 11 Dec 2026): a group class is paid per class; there are no monthly subscriptions.
  test "a class that had a monthly price offers no monthly choice, refuses one sent anyway, and is paid for each class" do
    make_monthly
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        sign_in_lisa
        get path
        assert_includes shown, "You can cancel a week for free until 24 hours before its class. After that you pay for that week's place."
        assert_includes shown, "We hold S$60 on your card for each student now."
        assert_includes shown, "For each week after this one, we hold it 6 days before the class."
        assert_not_includes shown, "if you join and then cancel"
        [ "How do you want to pay?", "monthly", "a month", "If you pay for each class" ].each { assert_not_includes shown, _1 }
        get "/#{coach.slug}"
        assert_not_includes shown, "a month"

        # A page opened before the change still has the choice on it.
        post "#{path}/join", params: { myself: "1", pay: "monthly" }
        follow_redirect!
        assert_includes shown, "This class is paid for each time, not monthly."
        post "#{path}/pay_monthly", params: { learner_id: Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name }.id }
        assert_response :not_found
        assert_equal [ 0, 0, 0, [], [] ], [ ClassMonth.count, GroupClassPlace.count, GroupClassMember.count, fake.held, fake.captured ]

        post "#{path}/join", params: { myself: "1" }
        follow_redirect!
        assert_includes shown, "Your place is booked"
        assert_not_includes shown, "month"
        assert_equal [ [ 6000 ], [ false ], 0 ], [ fake.held.map(&:last), GroupClassPlace.confirmed.pluck(:monthly).uniq, ClassMonth.count ]
      end

      # Daniel cancels the class: nobody is charged, the hold is let go, and nothing is said about a month.
      at = now + 1.hour
      travel_to(at) do
        GroupClasses::Cancel.new(coach, @class, scope: "this_class", reason: "other", detail: nil, note: nil, now: at).call
        ClassPaymentsJob.perform_now
        assert_equal [ [], [], 0 ], [ fake.held, fake.captured, CardRefund.count ]
        assert_nil Notification.where(user: lisa, kind: "class_cancelled").sole.data["month_back_cents"]
      end
    end
  end

  test "a student who paid a month before the change reads what happens after it, and can cancel the entire series" do
    make_monthly
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        learner = Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name }
        give_month(@class.group_class_series, learner: learner, payer: lisa, now: now)
        sign_in_lisa
        get path
        assert_includes shown, "Your place is booked"
        assert_includes shown, "December is paid for. From 1 January you pay for each class."
        assert_includes shown, "Just this class is Wed 16 Dec, 8:00 am. It isn't refunded. If you cancel the entire series, your place is kept " \
                               "until Thu 31 Dec, which is paid for, and you aren't charged again."
        [ "Pay monthly", "paying monthly", "on the 1st" ].each { assert_not_includes shown, _1 }

        post "#{path}/leave", params: { learner_id: learner.id, scope: "every_week", class_id: @class.id }
        follow_redirect!
        assert_includes shown, "The entire series is cancelled."
        assert_equal 1, shown.scan("Daniel has been told.").size
        assert_includes shown, "You have cancelled the entire series. Your place is kept until Thu 31 Dec, which is paid for."
        assert_equal [ 10_800 ], fake.captured.map(&:last)
      end
    end
  end

  test "a month whose payment was under way at the change is still paid on its own page, by whoever pays it only" do
    make_monthly
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        learner = Learner.find_or_create_by!(user: lisa) { _1.name = lisa.name }
        month = give_month(@class.group_class_series, learner: learner, payer: lisa, now: now, status: "starting")
        sign_in_lisa
        page = "/account/pay/month/#{month.id}"
        get page, params: { return_to: path }
        assert_includes shown, "Pay for December"
        assert_includes shown, "S$108 for the 3 classes left in December is taken from your card."
        assert_equal({ "done" => true }, approve_on(fake, page))
        get path
        assert_includes shown, "Your place is booked"
        assert_includes shown, "December is paid for. From 1 January you pay for each class."
        # The email's link, opened once it is paid or too late.
        get page
        assert_select "main p", "December is paid for."
        month.update_columns(status: "failed")
        get page
        assert_select "main p", "December can't be paid for any more."

        month.update!(payer: users(:marcus))
        get page
        assert_response :not_found
      end
    end
  end

  # The app's join does the same (StudentGroupClassJoinTest): the one who joins pays, with their own card.
  test "Tom, Chloe's other parent, adds her back for a week Lisa gave up: his card is needed and held, not Lisa's" do
    chloe = learners(:chloe)
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    give_card(lisa)
    with_payments do |fake|
      travel_to(now) do
        ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
        GroupClass.where(id: @class.id).update_all(status: "cancelled")
        @class = make_class("2026-12-16T08:00:00+08:00", repeats: true)
        GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Chloe" ]).call
        GroupClasses::Leave.new(@class, lisa, learner_id: chloe.id, scope: "this_class", now: now).call
        post "/auth/password", params: { email: tom.email, password: "correct-horse", return_to: path }
        post "#{path}/join", params: { child_names: [ "Chloe" ] }
        follow_redirect!
        assert_includes shown, "Add a card before you join."

        give_card(tom)
        get path
        assert_includes shown, "Adding Chloe back is for Wed 16 Dec only: you pay for that class, and Lisa still pays for the other weeks."
        post "#{path}/join", params: { child_names: [ "Chloe" ] }
      end
      series = @class.group_class_series
      later = GroupClassPlace.confirmed.where(learner: chloe, group_class: series.group_classes.where.not(id: @class.id))
      assert_equal [ lisa.id, [ lisa.id ], 3 ], [ series.members.confirmed.sole.payer_id, later.pluck(:payer_id).uniq, later.count ]
      travel_to(now + 5.minutes) { ClassPaymentsJob.perform_now } # lets Lisa's hold go
      place = @class.places.confirmed.find_by!(learner: chloe)
      assert_equal [ tom.id, tom.id ], [ place.payer_id, place.card_payments.open.sole.payer_id ]
      assert_equal [ place.card_payments.open.sole.intent_id ], fake.held.map(&:first)
    end
  end

  # The page said "for Wed 16 Dec only"; Lisa ends the weekly class before Tom taps the button.
  test "Tom's join form sends that it is for one week, and he gets no more when Lisa ends the weekly class first" do
    chloe = learners(:chloe)
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse", whatsapp_number: "+6591239999")
    [ lisa, tom ].each { give_card(_1) }
    with_payments do
      travel_to(now) do
        ParentLinks.accept(ParentLinks.create(lisa, chloe, now: now), tom, now: now)
        GroupClass.where(id: @class.id).update_all(status: "cancelled")
        @class = make_class("2026-12-16T08:00:00+08:00", repeats: true)
        GroupClasses::Join.new(@class, lisa, now: now, child_names: [ "Chloe" ]).call
        GroupClasses::Leave.new(@class, lisa, learner_id: chloe.id, scope: "this_class", now: now).call
        post "/auth/password", params: { email: tom.email, password: "correct-horse", return_to: path }
        get path
        promised = css_select("form[action$='/join'] input[name='one_week[]']").map { _1["value"] }
        assert_equal [ chloe.id ], promised
        assert_select "form[action$='/join'] input[name=one_week_class][value='#{@class.id}']"

        week = @class.group_class_series.group_classes.order(:starts_at).second
        GroupClasses::Leave.new(week, lisa, learner_id: chloe.id, scope: "every_week", now: now).call
        post "#{path}/join", params: { child_names: [ "Chloe" ], one_week: promised, one_week_class: @class.id }
      end
      assert_equal [ [ @class.id, tom.id ] ], GroupClassPlace.confirmed.where(learner: chloe).pluck(:group_class_id, :payer_id)
      assert_empty @class.group_class_series.members.confirmed
    end
  end

  test "someone else's place has no approval page" do
    give_card(users(:marcus))
    with_payments do |fake|
      fake.needs_action = true
      place = travel_to(now) { GroupClasses::Join.new(@class, users(:marcus), now: now, myself: true).call.place }
      travel_to(now) do
        sign_in_lisa
        get "/account/pay/class/#{place.id}"
        assert_response :not_found
      end
    end
  end

  test "an expired card with only a place in a class still to be held says the place may be given up" do
    give_card(lisa, expiry_month: 11, expiry_year: 2026)
    Lesson.where(payer: lisa).update_all(status: "completed")
    place = @class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    with_payments do
      travel_to(now) do
        sign_in_lisa
        get "/home"
        assert_select "section[aria-labelledby=home-card-expired] p", "Add a new one, or your places in group classes may be given up."
        place.update!(status: "cancelled")
        get "/home"
        assert_select "#home-card-expired", count: 0
      end
    end
  end

  test "a class that isn't paid for shows on Your card, the class page and the admin panel" do
    give_card(lisa)
    place = @class.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
    charge = UnpaidCharge.create!(group_class_place: place, payer: lisa, amount_cents: 6000, reason: "needs_approval")
    with_payments do
      travel_to(now) do
        sign_in_lisa
        get "/account/card"
        assert_includes shown, "S$60 for Chloe's class on Wed 16 Dec, 8:00 am isn't paid"
        assert_includes response.body, "/account/pay/class/#{place.id}"
        get path
        assert_includes shown, "You still have something to pay. Pay it before you join."
      end
      # Once it is over, its page says why and leads to where it is paid; to nobody else.
      after = t("2026-12-16 09:30")
      travel_to(after) do
        sign_in_lisa
        get path
        assert_includes shown, "S$60 for Chloe's place isn't paid yet: your bank wanted you to approve the payment. Pay it on Your card."
        assert_not_includes shown, "S$60 not paid yet", "said once"
        assert_select "a[href=?]", "/account/card?return_to=#{CGI.escape(path)}", text: "See what's owed"
        approvals = Student::App::ClassScreen.new(@class, lisa, now: after).call[:approvals]
        assert_equal [ [ "See what's owed", "https://hicoach.app/account/card" ] ], approvals.map { _1.values_at(:button, :web_url) }
        assert_empty GroupClasses::Page.new(@class, users(:marcus), now: after).payments_waiting
        charge.update!(paid_at: after, paid_to: "hicoach")
        assert_empty GroupClasses::Page.new(@class.reload, lisa, now: after).payments_waiting
        charge.update!(paid_at: nil, paid_to: nil)
      end
      sign_in_staff
      get admin_unpaid_lessons_path
      assert_response :ok
      assert_select "tbody td", text: /\AWed 16 Dec 2026, 8:00 am\s+\(class\)/ do
        assert_select "a[href=?]", admin_group_class_path(@class), "Wed 16 Dec 2026, 8:00 am"
      end
      assert_includes shown, "Chloe"
      get admin_student_path(lisa)
      assert_includes shown, "S$60 for the class on"
    end
    assert_not charge.paid?
  end

  test "the page says when cancelling stops being free, and the pop-up and the page say what a late one pays" do
    give_card(lisa)
    coach.update!(cancellation_window_hours: 24, cancellation_night_before_minute: nil)
    @class = make_class("2026-12-16T08:00:00+08:00")
    with_payments do
      travel_to(now) do
        sign_in_lisa
        get path
        assert_includes shown, "Free to cancel until Tue 15 Dec, 8:00 am. After that you pay for your place."
        assert_not_includes shown, "If weather stops"
        @class.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
        get path
        assert_includes shown, "If weather stops the class once it has started, the whole class counts as played, so the price stays the same."
        post "#{path}/join", params: { myself: "1" }
        get path
        assert_includes shown, "You aren't charged for cancelling. Daniel is told."
      end
      travel_to(t("2026-12-16 07:00")) do
        sign_in_lisa
        get path
        assert_includes shown, "It's less than 24 hours before the class, so you pay S$60 for the place."
        assert_not_includes shown, "You aren't charged for cancelling."
        assert_includes shown, "It's less than 24 hours before the class, so a place cancelled now is still paid for."
        assert_not_includes shown, "if you join and then cancel"
        post "#{path}/leave", params: { learner_id: Learner.find_by!(user: lisa).id, scope: "this_class" }
        follow_redirect!
        assert_includes shown, "The place is cancelled. Daniel has been told."
        assert_includes shown, "You cancelled after free cancellation ended, so you pay S$60 for your place. If the class still fills up, you pay nothing."
        assert_includes shown, "It's less than 24 hours before the class, so if you join and then cancel, you pay for your place."
      end
    end
  end

  # What the page and the app's screen both say, and the boxes that lead to paying.
  def said(user, at)
    group_class = GroupClass.find(@class.id)
    screen = Student::App::ClassScreen.new(group_class, user, now: at).call
    page = GroupClasses::Page.new(group_class, user, now: at)
    assert_equal [ page.intro, *page.late_lines ].compact, screen[:lines].drop(1)
    [ screen[:lines].drop(1).join(" "), screen[:approvals].map { _1[:line] } ]
  end

  # Chloe's place, which Lisa pays for, is cancelled an hour before the class. Tom is Chloe's other parent.
  def chloe_cancels_late(bank)
    @tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    travel_to(now) { ParentLinks.accept(ParentLinks.create(lisa, learners(:chloe), now: now), @tom, now: now) }
    give_card(lisa)
    travel_to(now) { GroupClasses::Join.new(@class, lisa, now: now, child_names: [ learners(:chloe).name ]).call }
    travel_to(t("2026-12-16 07:00")) do
      GroupClasses::Leave.new(@class, lisa, learner_id: learners(:chloe).id, scope: "this_class", now: Time.current).call
    end
    yield if block_given?
    travel_to(t("2026-12-16 08:30"))
    assert_equal [ "Chloe cancelled after free cancellation ended, so you pay S$60 for the place.", [] ], said(lisa, Time.current)
    travel_to(t("2026-12-16 09:01"))
    ClassPaymentsJob.perform_now
    bank.captured
  end

  test "a place cancelled late: once the class is charged, the page says what became of the payment" do
    with_payments do |bank|
      assert_equal [ 6000 ], chloe_cancels_late(bank).map(&:last)
      cancelled = "Chloe cancelled after free cancellation ended."
      assert_equal [ "#{cancelled} S$60 charged to your card.", [] ], said(lisa, Time.current)
      assert_equal [ "#{cancelled} S$60 charged to Lisa's card.", [] ], said(@tom, Time.current)
      assert_equal "It's too late to join this one. Ask Daniel if another class is coming up.", said(users(:marcus), Time.current).first

      payment = CardPayment.find_by!(status: "charged")
      refund = payment.card_refunds.create!(amount_cents: 6000, status: "done")
      assert_equal "#{cancelled} S$60 charged to your card, S$60 went back.", said(lisa, Time.current).first
      refund.destroy!
      bank.dispute_becomes("dst_1", intent_id: payment.intent_id, stage: "CHARGEBACK", status: "LOST", amount_cents: 6000)
      Payments::Chargeback.new("dst_1", now: Time.current).call
      assert_equal "#{cancelled} S$60 charged to your card, S$60 taken back by the bank.", said(lisa, Time.current).first
    end
  end

  test "someone who came and owes for it still reads why the price is for more students, and the amount once" do
    with_payments do |bank|
      [ lisa, users(:marcus) ].each { give_card(_1) }
      travel_to(now) do
        GroupClasses::Join.new(@class, lisa, now: now, child_names: [ learners(:chloe).name ]).call
        GroupClasses::Join.new(@class, users(:marcus), now: now, myself: true).call
      end
      travel_to(t("2026-12-16 07:00")) do
        GroupClasses::Leave.new(@class, users(:marcus), learner_id: learners(:marcus).id, scope: "this_class", now: Time.current).call
      end
      bank.intent_becomes(CardPayment.find_by!(payer: lisa).intent_id, "CANCELLED")
      bank.decline_with = "insufficient_funds"
      travel_to(t("2026-12-16 09:01"))
      ClassPaymentsJob.perform_now
      assert_equal [ "1 student cancelled late and still counted, so the price is the one for 2 students.",
                     [ "S$60 for Chloe's place isn't paid yet: your card was declined. Pay it on Your card." ] ], said(lisa, Time.current)
    end
  end

  test "a place cancelled late that couldn't be charged: the one who owes reads it once, with the way to pay" do
    with_payments do |bank|
      chloe_cancels_late(bank) do
        bank.intent_becomes(CardPayment.sole.intent_id, "CANCELLED")
        bank.decline_with = "insufficient_funds"
      end
      cancelled = "Chloe cancelled after free cancellation ended."
      assert_equal [ cancelled, [ "S$60 for Chloe's place isn't paid yet: your card was declined. Pay it on Your card." ] ], said(lisa, Time.current)
      assert_equal [ "#{cancelled} S$60 not paid yet.", [] ], said(@tom, Time.current)
      sign_in_lisa
      get path
      assert_select "a[href=?]", "/account/card?return_to=#{CGI.escape(path)}", text: "See what's owed"
      UnpaidCharge.sole.update!(paid_at: Time.current, paid_to: "hicoach")
      assert_equal [ "#{cancelled} S$60 paid to HiCoach.", [] ], said(lisa, Time.current)
    end
  end

  test "once weather has stopped the class, the page says what the student pays" do
    give_card(lisa)
    @class.update!(weather_step_minutes: 15)
    with_payments do
      travel_to(now) do
        sign_in_lisa
        post "#{path}/join", params: { myself: "1" }
      end
      travel_to(t("2026-12-16 08:25")) do
        GroupClasses::WeatherStop.new(@class, now: Time.current).report(stopped_at: t("2026-12-16 08:20"))
        sign_in_lisa
        get path
        assert_includes shown, "Weather stopped the class at 8:20 am. 30 min counts as played, so you pay S$30."
      end
    end
  end

  test "a card found from before while something is owed keeps the way back to the class, and who was picked" do
    CoachStudent.create!(coach_profile: coach, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    with_payments do |fake|
      travel_to(now) do
        sign_in_lisa
        lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
        UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
        post "#{path}/join", params: { children: [ "Chloe" ] }
        # A card form was finished, and its answer never came.
        fake.complete_setup(Payments::StartCard.new(lisa).call.with_indifferent_access.fetch(:intent_id))
        post "/account/card/setup", params: { return_to: path }, as: :json
        assert_equal "/account/card?#{{ return_to: path }.to_query}", response.parsed_body["next"]
        get response.parsed_body["next"]
        assert_select "form[action='/account/card/pay'] input[name=return_to][value='#{path}']"
        post "/account/card/pay", params: { return_to: path }
        get path
        assert_select "input[name='children[]'][value=Chloe][checked]"
      end
    end
  end
end
