require "test_helper"

# While HiCoach is closed for a short while (Paused), no page of hicoach.app and no screen of the app offers a payment,
# a bank's approval or a new card that the server then refuses. It is Mon 14 Dec 2026, 9 am, and Lisa Moh pays for Chloe.
class ClosedOffersNothingRefusedTest < ActionDispatch::IntegrationTest
  STUDENT = "/api/v1/student".freeze
  BLOCKED = "You can't book another lesson until this is paid.".freeze
  LATER = "HiCoach is closed for a short while. This payment can't be made until it is open again.".freeze

  setup { travel_to t("2026-12-14 09:00") }

  def lisa = users(:lisa)
  def daniel = coach_profiles(:daniel)
  def close(**choices) = Pause.create!(reason: "A fault", started_at: Time.current, **choices)

  def signed_in
    @headers = auth(:lisa)
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/account" }
  end

  def page(path)
    get path
    assert_response :ok
    css_select("main").text.squish
  end

  def screen(path)
    get path, headers: @headers
    assert_response :ok
    response.parsed_body
  end

  def refused(path, headers: nil)
    post path, headers: headers, as: :json
    assert_response :service_unavailable
  end

  def lesson(starts, **attributes) = create_confirmed(learner: :chloe, payer: lisa, starts_at: t(starts), ends_at: t(starts) + 1.hour, **attributes)

  def asked_by_bank(**subject)
    CardPayment.create!(payer: lisa, payment_card: @card, amount_cents: 8000, status: "needs_action", intent_id: "int_#{SecureRandom.hex(4)}", **subject)
  end

  def owes(reason) = UnpaidCharge.create!(lesson: lesson("2026-12-10 10:00", status: "completed"), payer: lisa, amount_cents: 8000, reason: reason)

  # What "Your card" says and offers, the same on hicoach.app and in the app: the hint, Pay now, the bank's approval, the
  # button for a card, and the line under it.
  def your_card
    get "/account/card"
    web = [ css_select("#card-owed ~ .web-hint").text.presence, css_select("form[action='/account/card/pay'] button").text.presence,
            css_select("a").any? { _1.text == Student::CardPage::APPROVE }, css_select("#card-start").text.presence ]
    app = screen("#{STUDENT}/card")
    owed = app["owed"] || {}
    assert_equal web, [ owed["hint"], owed["pay_button"], Array(owed["lines"]).any? { _1["approve"] }, app["add_button"] ]
    assert_equal app["add_button"].nil?, app["browser_line"].nil?
    [ *web, app["facts_line"][/\AYou can.*/] ]
  end

  test "Your card, with a card and something the bank wants to approve" do
    with_payments do
      @card = give_card(lisa)
      owes("needs_approval")
      signed_in
      pause = close(cards_stopped: true)
      change_later = "You can use a different card once HiCoach is open again."
      assert_equal [ "#{BLOCKED} You can pay it once HiCoach is open again.", nil, false, nil, change_later ], your_card

      pause.update!(cards_stopped: false)
      assert_equal [ "#{BLOCKED} Pay now with your card.", "Pay S$80 now", true, nil, change_later ], your_card

      pause.update!(ended_at: Time.current)
      assert_equal [ "#{BLOCKED} Pay now with your card, or use a different card: it is taken from the card you add.", "Pay S$80 now", true,
                     "Use a different card", nil ], your_card
    end
  end

  test "Your card, with none saved, whether something is owed or not" do
    with_payments do
      signed_in
      pause = close
      add_later = "You can add a card once HiCoach is open again."
      assert_equal [ nil, nil, false, nil, add_later ], your_card
      charge = owes("no_card")
      assert_equal [ "#{BLOCKED} You can pay it once HiCoach is open again.", nil, false, nil, add_later ], your_card
      refused "/account/card/setup"
      refused "#{STUDENT}/card/setup", headers: @headers

      pause.update!(ended_at: Time.current)
      assert_equal [ "#{BLOCKED} It is taken from the card you add.", nil, false, "Add a card", nil ], your_card
      charge.destroy!
      assert_equal [ nil, nil, false, "Add a card", nil ], your_card
    end
  end

  test "a payment the bank wants to approve: Home, the lesson's page, the class's page and the approval's own page" do
    with_payments do
      @card = give_card(lisa)
      booked = lesson("2026-12-16 10:00")
      asked_by_bank(lesson: booked)
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      klass = GroupClasses::Create.new(daniel, ActionController::Parameters.new(
        starts_at: "2026-12-18T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang", capacity: 2, min_students: 1, title: "Clinic",
        rates: [ { students: 1, hourly_rate_cents: 8000 }, { students: 2, hourly_rate_cents: 6000 } ]
      ), now: Time.current).call
      place = klass.places.create!(learner: learners(:chloe), payer: lisa, status: "confirmed")
      asked_by_bank(group_class_place: place)
      signed_in
      pages = [ "/home", "/home/lessons/#{booked.id}", "/g/#{klass.shared_code}" ]
      offered = lambda do
        lesson_screen = screen("#{STUDENT}/lessons/#{booked.id}")
        [ pages.map { page(_1).include?("Approve the payment") }, !screen("#{STUDENT}/home")["to_approve"].nil?, !lesson_screen["approve"].nil?,
          screen("#{STUDENT}/group_classes/#{klass.id}")["approvals"].any? ]
      end
      approvals = { "/account/pay/#{booked.id}" => "#{STUDENT}/payments/lessons/#{booked.id}",
                    "/account/pay/class/#{place.id}" => "#{STUDENT}/payments/class_places/#{place.id}" }

      pause = close(cards_stopped: true)
      assert_equal [ [ false ] * 3, false, false, false ], offered.call
      line = "Your bank wants you to approve the payment for this lesson. It can't be approved while HiCoach is closed."
      assert_includes page(pages.second), line
      assert_includes screen("#{STUDENT}/lessons/#{booked.id}")["alerts"], line
      approvals.each do |web, app|
        assert_includes page(web), LATER
        assert_select "#pay-start", 0
        assert_no_match "Approve it by", response.body
        assert_equal [ LATER, nil, nil, nil, nil ], screen(app).values_at("nothing_line", "button", "money_line", "browser_line", "deadline_line")
        refused "#{web}/setup"
        refused "#{app}/setup", headers: @headers
      end

      # Closed with the cards going on, it can be approved.
      pause.update!(cards_stopped: false)
      assert_equal [ [ true ] * 3, true, true, true ], offered.call
      approvals.each do |web, app|
        assert_includes page(web), "Approve it by"
        assert_select "#pay-start", "Approve with your bank"
        assert_equal [ nil, "Approve with your bank" ], screen(app).values_at("nothing_line", "button")
      end
    end
  end

  test "a request the bank wants to approve, and a hold that was lost, say it on the lesson's page without a button" do
    with_payments do
      @card = give_card(lisa)
      asked = lesson("2026-12-17 10:00", status: "waiting_for_coach")
      asked_by_bank(lesson: asked)
      soon = lesson("2026-12-15 10:00")
      lost = CardPayment.create!(lesson: soon, payer: lisa, payment_card: @card, amount_cents: 8000, status: "released", intent_id: "int_lost",
                                 held_at: t("2026-12-12 08:00"), settled_at: t("2026-12-14 08:00"))
      LostHold.create!(lesson: soon, card_payment: lost, status: "waiting")
      signed_in
      lines = { asked => [ "Your bank wants you to approve the payment for this lesson. It can't be approved while HiCoach is closed.", "Approve the payment" ],
                soon => [ "We can't hold the payment for this lesson any more. It can't be fixed while HiCoach is closed.", "Fix the payment" ] }

      pause = close(cards_stopped: true)
      lines.each do |one, (line, button)|
        shown = page("/home/lessons/#{one.id}")
        assert_includes shown, line
        assert_not_includes shown, button
        assert_equal [ [ line ], nil ], screen("#{STUDENT}/lessons/#{one.id}").values_at("alerts", "approve")
      end

      pause.update!(ended_at: Time.current)
      lines.each do |one, (line, button)|
        shown = page("/home/lessons/#{one.id}")
        assert_not_includes shown, line
        assert_includes shown, button
        assert_equal button, screen("#{STUDENT}/lessons/#{one.id}").dig("approve", "label")
      end
    end
  end

  test "a package can't be bought or approved, nor its renewal turned on, until HiCoach is open" do
    with_payments do
      @card = give_card(lisa)
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      link = PackageLink.create!(coach_profile: daniel, package: package, payer: lisa, learner: learners(:chloe))
      signed_in
      post "/p/#{link.display_code}/buy"
      purchase = PackagePurchase.find_by!(package_link: link)
      purchase.update!(auto_renew: false)
      link = PackageLink.create!(coach_profile: daniel, package: package, payer: lisa, learner: learners(:chloe))
      path = "/p/#{link.display_code}"
      switch = "/account/packages/#{purchase.id}/auto_renew_on"

      pause = close
      [ path, "#{path}?approve=1" ].each do |address|
        assert_includes page(address), PackageLinks::Page::PAUSED_LINE
        assert_select "#buy, #pay-start", 0
      end
      buy = screen("#{STUDENT}/package_links/#{link.display_code}")["buy"]
      assert_equal [ nil, { "line" => PackageLinks::Page::PAUSED_LINE, "button" => nil, "web_url" => nil } ], buy.values_at("api_path", "blocked")
      page("/home")
      assert_select "form[action='#{switch}']", 0
      assert_empty screen("#{STUDENT}/packages")["coaches"].flat_map { _1["packages"] }

      pause.update!(ended_at: Time.current)
      page(path)
      assert_select "#buy"
      page("/home")
      assert_select "form[action='#{switch}']"
      assert_nil screen("#{STUDENT}/package_links/#{link.display_code}").dig("buy", "blocked")
      assert_equal [ purchase.id ], screen("#{STUDENT}/packages")["coaches"].flat_map { _1["packages"] }.pluck("id")
    end
  end

  test "a coach's packages: none to pick, and no way to the list from their booking page, until HiCoach is open" do
    with_payments do
      CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
      package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
      signed_in
      list, app = "/#{daniel.slug}/packages", "#{STUDENT}/coaches/#{daniel.slug}"
      offered = lambda do
        [ page("/#{daniel.slug}").include?(PackageLinks::Offered::BUTTON), page(list).include?(PackageLinks::Offered::SEE_BUTTON),
          screen("#{app}/packages")["packages"].any? ]
      end

      pause = close
      assert_equal [ false ] * 3, offered.call
      assert_includes page(list), PackageLinks::Offered::CLOSED_LINE
      assert_equal [ PackageLinks::Offered::CLOSED_LINE, nil, nil ], screen("#{app}/packages").values_at("line", "book_button", "help")
      assert_no_difference("PackageLink.count") { post "#{list}/#{package.id}" }
      assert_redirected_to list

      pause.update!(ended_at: Time.current)
      assert_equal [ true ] * 3, offered.call
    end
  end

  test "staff and whoever they let in are offered everything, as they are refused nothing" do
    with_payments do
      signed_in
      close(cards_stopped: true, let_in_emails: [ lisa.email ])
      owes("no_card")
      assert_equal [ "#{BLOCKED} It is taken from the card you add.", nil, false, "Add a card", nil ], your_card
    end
  end
end
