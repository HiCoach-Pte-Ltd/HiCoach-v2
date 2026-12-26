require "test_helper"
require "support/browser_test"

# What the web pages' own scripts do, in a real browser: where one of them stopped working, a person would pay twice, not
# know whether they paid, or lose what they picked and typed. What the server answers is in each page's own tests.
# Sat 12 Dec 2026, 8:45 am.
class WebPageScriptsTest < BrowserTest
  BOOKING = "/daniel-reyes".freeze
  UNCHECKED = Payments::PageBand::UNCHECKED
  CHECK_AGAIN = Payments::PageBand::CHECK_AGAIN

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
  end

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)

  def lisa_with_a_card
    give_card(lisa)
    signed_in(lisa)
  end

  # Daniel's package of 10 hours for S$955, for Lisa. Gives its page's address.
  def package_page
    @package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    "/p/#{PackageLink.create!(coach_profile: daniel, package: @package, payer: lisa, learner: learners(:chloe)).display_code}"
  end

  # The form says it is done, and HiCoach's answer to "is it paid?" is lost on the way. The block looks at the page while it
  # waits for the answer, and once it knows that it got none. Then the page asks again when told to, and only then goes on.
  def finish_with_a_lost_answer(id, path)
    between.hold = between.lose = "POST #{path}"
    bank_says("success")
    wait_until("the check with HiCoach") { times_sent("POST #{path}") == 1 }
    yield if block_given?
    between.let_go
    assert_selector "##{id}-error", text: UNCHECKED
    assert_selector "##{id}-start", text: CHECK_AGAIN
    yield :unchecked if block_given?
    next_page { find("##{id}-start").click }
    assert_equal 2, times_sent("POST #{path}")
  end

  test "a package the bank approved: the page says it is finishing, and an answer that is lost is asked for again, not paid again" do
    lisa_with_a_card
    with_payments do |fake|
      fake.needs_action = true
      page = package_page
      open_page(page)
      next_page { find("#buy-pay").click }
      find("#pay-start").click
      fake.approve(bank_form)
      finish_with_a_lost_answer("pay", "#{page}/pay") do |unchecked|
        assert_selector "#pay-lead", text: PackageLinks::Page::FINISHING unless unchecked
        assert_no_selector "#pay-not-now" # no way out of a payment that may be made
        assert_no_selector "#pay-form" # nothing to approve a second time
        assert_equal unchecked.present?, has_selector?("#pay-start", wait: 0)
      end
      assert_text "Your package is bought"
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "a PayNow code that was paid: a lost answer is asked for again, and no second code is made" do
    lisa_with_a_card
    with_paynow do |fake|
      page = package_page
      open_page(page)
      find("#paynow-start").click
      pay_paynow(fake, bank_form)
      assert_no_selector "#buy-pay" # one way to pay at a time
      finish_with_a_lost_answer("paynow", "#{page}/pay")
      assert_text "Your package is bought"
      assert_equal 1, times_sent("POST #{page}/paynow")
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "a lesson's payment the bank approved: a lost answer is asked for again, and the money is held once" do
    lisa_with_a_card
    with_payments do |fake|
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      page = "/account/pay/#{lesson.id}"
      open_page(page)
      find("#pay-start").click
      fake.approve(bank_form)
      finish_with_a_lost_answer("pay", page) { assert_no_selector "#pay-form" } # nothing to approve a second time
      assert_equal 1, times_sent("POST #{page}/setup")
      assert_equal [ 8000 ], fake.held.map(&:last)
      assert_equal [ "held" ], lesson.card_payments.pluck(:status)
    end
  end

  test "Pay and Accept pressed twice send one payment and one answer" do
    lisa_with_a_card
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    with_payments do |fake|
      params = ActionController::Parameters.new(student: { new: true }, starts_at: "2026-12-16T08:00:00+08:00",
                                                duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court",
                                                court_booker: "student")
      link = "/l/#{LessonLinks::Create.new(daniel, params, now: Time.current).call.display_code}"
      package = package_page
      [ [ package, "#{package}/buy", "#buy-pay" ], [ link, "#{link}/confirm", "#link-confirm [type=submit]" ] ].each do |page, path, button|
        between.start
        open_page(page)
        assert_equal 1, press_twice(button, "POST #{path}")
      end
      assert_equal [ 95_500 ], fake.captured.map(&:last)
      assert_equal 1, Lesson.where(payer: lisa, status: "confirmed", starts_at: t("2026-12-16 08:00")).count
    end
  end

  test "Pay whose answer never came, and the page stays: it says so after a while, and pressed again it is paid once" do
    lisa_with_a_card
    with_payments do |fake|
      page = package_page
      open_page(page)
      words = find("#buy-pay").text
      between.hold = "POST #{page}/buy"
      # Half a minute passes in half a second; meanwhile Stop is pressed, as Chrome answers no test before that.
      execute_script(<<~JS)
        var later = window.setTimeout;
        window.setTimeout = function (run, ms) { return later(run, ms === 30000 ? 1500 : ms); };
        later(function () { document.getElementById("buy-pay").click(); }, 50);
        later(function () { window.whileSent = document.getElementById("buy-pay").textContent; window.stop(); }, 700);
      JS
      assert_selector "#buy .web-error", text: "No answer yet. Check your connection, then try again."
      assert_equal [ "Paying S$955", words ], [ evaluate_script("window.whileSent"), find("#buy-pay").text ]
      next_page do
        find("#buy-pay").click
        between.let_go
      end
      assert_equal 2, times_sent("POST #{page}/buy")
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "a chat message whose answer was lost is still in the box when the page is opened again, and sent again it is one message" do
    lisa_with_a_card
    open_page("/chat/daniel-reyes")
    fill_in "text", with: "See you at 5"
    between.hold = "POST /chat/daniel-reyes/messages"
    execute_script("setTimeout(function () { document.querySelector('.web-chat-send').click(); }, 50); setTimeout(function () { window.stop(); window.stopped = true; }, 700)")
    wait_until("Stop") { evaluate_script("window.stopped") }
    between.let_go
    wait_until("the message") { Message.exists?(sender: lisa, body: "See you at 5") }
    next_page { page.driver.browser.navigate.refresh }
    assert_equal "See you at 5", find("#chat-text").value
    next_page { find(".web-chat-send").click }
    assert_equal 2, times_sent("POST /chat/daniel-reyes/messages")
    assert_equal 1, Message.where(sender: lisa, body: "See you at 5").count
    assert_equal "", find("#chat-text").value
  end

  test "a chat message that went is said, and the box has the focus for the next one" do
    signed_in(lisa)
    open_page("/chat/daniel-reyes")
    assert_equal "", page.evaluate_script("document.getElementById('chat-arrived').textContent")
    find("#chat-text").fill_in with: "See you at 5"
    next_page { find(".web-chat-send").click }
    wait_until("Sent") { page.evaluate_script("document.getElementById('chat-arrived').textContent") == "Sent" }
    assert_equal "chat-text", page.evaluate_script("document.activeElement.id")
  end

  test "the price went up while the page was open: the PayNow button takes nothing, and the page opens again with the new price" do
    lisa_with_a_card
    with_paynow do |fake|
      page = package_page
      open_page(page)
      @package.update!(price_cents: 150_000)
      next_page { find("#paynow-start").click }
      assert_text "The price changed. Check the new price and try again."
      assert_no_selector "#bank-form"
      assert_empty PackagePurchase.where(payer: lisa)

      find("#paynow-start").click
      assert_equal 150_000, fake.intent(bank_form).amount_cents
    end
  end

  test "the credit lasts shorter by now: the PayNow button and the bank's step take nothing, and each goes on when pressed again" do
    changed = "How long the credit lasts has changed, so nothing is bought yet. Check it and press again."
    lisa_with_a_card
    with_paynow do |fake|
      open_page(package_page)
      @package.update!(expiry_weeks: 4)
      next_page { find("#paynow-start").click }
      assert_text changed
      assert_text "9 Jan 2027"
      assert_no_selector "#bank-form"

      fake.needs_action = true
      next_page { find("#buy-pay").click }
      fake.needs_action = false
      @package.update!(expiry_weeks: 8)
      next_page { find("#pay-start").click }
      assert_text changed
      assert_empty PackagePurchase.where(payer: lisa, status: %w[starting paid])
      find("#pay-start").click
      assert_selector "#bank-form"
      assert_equal 8, PackagePurchase.find_by!(payer: lisa, status: "starting").expiry_weeks
    end
  end

  test "a place picked on the booking page: a distance charge that is now also charged with no trip is said before anything is booked" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home, surcharge_when_no_trip: false)
    lisa_with_a_card
    with_places do
      with_trips do
        open_page(BOOKING)
        find("[data-day='day-2026-12-13']").click
        find("label:has(#{PICKED.first})").click
        find("details:has(#book-place) > summary").click
        pick = lambda do |says|
          find("#book-place").set("")
          find("#book-place").set("kallang tennis")
          find(".web-place-option", text: "Kallang Tennis Centre").send_keys(:enter)
          assert_text says
        end
        pick.("It isn't charged if the lesson is cancelled.")
        daniel.update!(surcharge_when_no_trip: true)
        next_page { find("[data-book-form] [type=submit]").click }
        assert_text "Pick the place again to see it, then ask."
        assert_not Lesson.exists?(payer: lisa, created_via: "student_booking")

        find("details:has(#book-place) > summary").click if has_no_selector?("#book-place", wait: 0)
        pick.("It is still charged if you cancel late")
        next_page { find("[data-book-form] [type=submit]").click }
        assert Lesson.find_by!(payer: lisa, created_via: "student_booking").surcharge_when_no_trip
      end
    end
  end

  test "a card found as its form is opened, with something owed: the page still knows the way back to the package" do
    signed_in(lisa)
    lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("2026-12-10 10:00"), ends_at: t("2026-12-10 11:00"))
    UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    with_payments do |fake|
      back = package_page
      open_page("/account/card?#{{ return_to: back }.to_query}")
      fake.complete_setup(Payments::StartCard.new(lisa).call.with_indifferent_access.fetch(:intent_id))
      next_page { find("#card-start").click }
      assert_button "Pay S$80 now"
      assert_selector "a.web-head-back[href='#{back}']"
    end
  end

  test "a new card: what the bank refuses is said and the same form takes another, and a card saved is asked for once" do
    signed_in(lisa)
    with_payments do |fake|
      open_page("/account/card")
      find("#card-start").click
      intent = bank_form
      bank_says("error", { error: { message: "Your card was declined." } })
      assert_selector "#card-error", text: "Your card was declined."
      assert_equal intent, bank_form
      assert_equal 0, times_sent("POST /account/card")

      fake.complete_setup(intent, last4: "5454", brand: "mastercard")
      # Both at once: after the first alone the next page could already be there, which has no form to say the second.
      next_page { execute_script("window.bankSays('success'); window.bankSays('success')") }
      assert_text Student::CardPage::SAVED
      assert_text "5454"
      assert_equal [ 1, 1 ], [ times_sent("POST /account/card/setup"), times_sent("POST /account/card") ]
      assert_equal [ "5454" ], lisa.payment_cards.active.pluck(:last4)
    end
  end

  test "a card added on the way to a package: the form opens by itself, and once the card is saved the package's page is there" do
    signed_in(lisa)
    with_payments do |fake|
      page = package_page
      open_page("/account/card?#{{ return_to: page }.to_query}")
      assert_selector "#bank-form"
      fake.complete_setup(bank_form)
      next_page { bank_says("success") }
      assert_current_path page
      assert_text Student::CardPage::SAVED
      assert_selector "#buy-pay", text: "Pay S$955"
    end
  end

  test "more came to be owed while the card was typed: the card is saved, nothing is taken, and the page says the new amount first" do
    signed_in(lisa)
    owe = lambda do |day|
      lesson = create_confirmed(learner: :chloe, payer: lisa, status: "completed", starts_at: t("#{day} 10:00"), ends_at: t("#{day} 11:00"))
      UnpaidCharge.create!(lesson: lesson, payer: lisa, amount_cents: 8000, reason: "issuer_declined")
    end
    with_payments do |fake|
      owe.("2026-12-10")
      open_page("/account/card?#{{ return_to: package_page }.to_query}")
      find("#card-start").click
      fake.complete_setup(bank_form)
      owe.("2026-12-11")
      next_page { bank_says("success") }
      assert_text Copy.refusal("amount_changed")
      assert_button "Pay S$160 now"
      assert_empty fake.captured
    end
  end

  test "Renew automatically switched off stays off, paid by PayNow or approved with the bank" do
    lisa_with_a_card
    with_paynow do |fake|
      page = package_page
      off = -> { find("[name=auto_renew][type=checkbox]", visible: :all).then { execute_script("arguments[0].click()", _1) if _1.checked? } }
      open_page(page)
      off.call
      find("#paynow-start").click
      bank_form
      assert_equal false, PackagePurchase.find_by!(payer: lisa).auto_renew

      open_page(page)
      off.call
      fake.needs_action = true
      next_page { find("#buy-pay").click }
      find("#pay-start").click
      fake.approve(bank_form)
      next_page { bank_says("success") }
      assert_text "Your package is bought"
      assert_equal false, PackagePurchase.find_by!(payer: lisa, status: "paid").auto_renew
    end
  end

  test "a PayNow code that ran out: the page says so, and its button makes a new one, which can be paid" do
    lisa_with_a_card
    with_paynow do |fake|
      open_page(package_page)
      find("#paynow-start").click
      old = bank_form
      bank_says("error", { error: { message: "This code has expired." } })
      assert_selector "#paynow-error", text: "This code has expired."
      assert_selector "#paynow-start", text: "Get a new code"
      find("#paynow-start").click
      assert_no_selector "#bank-form", text: old
      pay_paynow(fake, bank_form)
      next_page { bank_says("success") }
      assert_text "Your package is bought"
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "while the card is paying, PayNow's button opens no code beside it" do
    lisa_with_a_card
    with_paynow do |fake|
      page = package_page
      open_page(page)
      between.hold = "POST #{page}/buy"
      # The page presses, as Chrome answers no test while the next one is on its way.
      next_page do
        execute_script(<<~JS)
          setTimeout(function () { document.getElementById("buy-pay").click(); }, 50);
          setTimeout(function () { document.getElementById("paynow-start").click(); fetch("/stand-in/pressed-paynow"); }, 700);
        JS
        wait_until("both presses") { times_sent("GET /stand-in/pressed-paynow") == 1 }
        between.let_go
      end
      assert_text "Your package is bought"
      assert_equal 0, times_sent("POST #{page}/paynow")
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  # Picks Sunday 9 am every week for a new child, with a place and a note.
  PICKED = [ "[name='times[]'][value='2026-12-13T09:00:00+08:00']", "[name=repeat]", "[name=learner_id][value=new]" ].freeze
  TYPED = { "#book-child-name" => "Benjamin Moh", "#book-child-year" => "2016", "#book-place" => "Condo court, East Coast", "#book-note" => "Backhand, please." }.freeze

  def fill_in_booking
    find("[data-day='day-2026-12-13']").click
    PICKED.each { find("label:has(#{_1})").click }
    %w[#book-place #book-note].each { find("details:has(#{_1}) > summary").click }
    TYPED.each { |box, words| find(box).then { _1.tag_name == "select" ? _1.select(words) : _1.set(words) } }
  end

  def filled_in = PICKED.map { find(_1, visible: :all).checked? } + TYPED.keys.map { find(_1, visible: :all).value }
  FILLED_IN = [ true, true, true, *TYPED.values ].freeze

  test "what is picked and typed on the booking page is still there after a reload, and gone at another visit" do
    lisa_with_a_card
    open_page(BOOKING)
    fill_in_booking
    next_page { page.driver.browser.navigate.refresh }
    assert_equal FILLED_IN, filled_in
    assert_selector "[data-book-picked]", text: "9:00"

    open_page("/home")
    open_page(BOOKING)
    assert_not_includes filled_in, "Backhand, please."
  end

  # The sign-in runs out while the form is being filled in: Book now opens the page signed out, saying so.
  def press_after_the_sign_in_ran_out
    lisa_with_a_card
    open_page(BOOKING)
    fill_in_booking
    page.driver.browser.manage.delete_all_cookies
    next_page { find("[data-book-form] [type=submit]").click }
    assert_selector ".web-out-of-date", text: "nothing was sent"
    assert_not Learner.exists?(name: "Benjamin Moh")
  end

  def sign_in_on_the_page(user)
    first("a[href='#sign-in']").click
    sign_in_in_the_box(user)
  end

  def sign_in_in_the_box(user)
    find("#sign-in summary").click if has_no_selector?("#sign-in [name=email]", wait: 0)
    find("#sign-in [name=email]").set(user.email)
    find("#sign-in [name=password]").set("correct-horse")
    next_page { find("#sign-in form [type=submit]").click }
    assert_link "Account"
  end

  test "a sign-in that ran out loses nothing that was typed: signed in again, Book now sends it" do
    with_payments do |fake|
      press_after_the_sign_in_ran_out
      sign_in_on_the_page(lisa)
      assert_equal FILLED_IN, filled_in
      find("label:has([name=repeat])").click
      assert_selector "[data-book-money-line]", text: "S$80 is held on your card"
      next_page { find("[data-book-form] [type=submit]").click }
      asked = Lesson.find_by!(student_note_for_coach: "Backhand, please.")
      assert_equal [ "Benjamin Moh", t("2026-12-13 09:00"), [ 8000 ] ], [ asked.learner.name, asked.starts_at, fake.held.map(&:last) ]
    end
  end

  test "another account that signs in on the same tab sees nothing of what was typed" do
    users(:marcus).update!(password: "correct-horse")
    press_after_the_sign_in_ran_out
    sign_in_on_the_page(users(:marcus))
    assert_no_text "Lisa"
    boxes = evaluate_script("Array.from(document.querySelectorAll('[data-book-form] input, [data-book-form] textarea')).map(function (box) { return box.value; })")
    assert_operator boxes.size, :>, 10
    assert_empty boxes & TYPED.values
  end

  def press(*keys) = page.driver.browser.action.then { |to| keys.size > 1 ? to.key_down(keys.first).send_keys(keys.last).key_up(keys.first) : to.send_keys(keys.first) }.perform
  def focus_in?(css) = evaluate_script("!!document.activeElement.closest(arguments[0])", css)

  test "Tab stays in an open pop-up, forwards and back, and Escape goes back to what opened it" do
    open_page(BOOKING)
    first("a[href='#sign-in']").send_keys(:enter)
    assert_selector "#sign-in"
    find("#sign-in .web-popover-close").send_keys(:tab)
    assert focus_in?("#sign-in summary"), "from the last button to the first"
    press(:shift, :tab)
    assert focus_in?("#sign-in .web-popover-close"), "and back"
    press(:escape)
    assert_no_selector "#sign-in"
    assert focus_in?("a[href='#sign-in']")
    press(:tab)
    assert_not focus_in?("#sign-in"), "closed, it keeps nothing"
  end

  test "on a computer, a click on the box behind an open pop-up closes it, and what is typed next goes in that box" do
    was = current_window.size
    current_window.resize_to(1280, 900)
    signed_in(lisa)
    open_page("/chat/daniel-reyes")
    find("#chat-text").set("See you at 5")
    next_page { find(".web-chat-send").click } # The menu is there once there is a chat.
    find(".web-chat-menu").click
    find("#chat-menu .web-popover-close").send_keys(:tab)
    page.driver.browser.action.move_to(find("#chat-text").native, -270, 0).click.send_keys("hello").perform # its end, beside the pop-up
    assert_no_selector "#chat-menu"
    assert_equal "hello", find("#chat-text").value
  ensure
    current_window.resize_to(*was)
  end

  test "Buy by card that the bank wants to approve: the focus is on the line that says so, with its button next" do
    lisa_with_a_card
    with_payments do |fake|
      fake.needs_action = true
      open_page(package_page)
      next_page { find("#buy-pay").click }
      assert focus_in?("#pay-lead")
      press(:tab)
      assert focus_in?("#pay-start")
    end
  end

  test "a place picked on a lesson link: the page opens again with the focus on it" do
    lisa_with_a_card
    with_places do
      params = ActionController::Parameters.new(student: { new: true }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60,
                                                repeats: false, place_chosen_by: "student", court_booker: "student")
      open_page("/l/#{LessonLinks::Create.new(daniel, params, now: Time.current).call.display_code}")
      find("#place-input").set("kallang tennis")
      next_page { find(".web-place-option", text: "Kallang Tennis Centre").send_keys(:enter) }
      assert focus_in?(".web-place-picked")
      assert_equal "Change", (press(:tab); evaluate_script("document.activeElement.textContent"))
    end
  end

  INSTAGRAM = "Mozilla/5.0 (Linux; Android 14; SM-S918B; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/131.0.0.0 Mobile Safari/537.36 Instagram 361.0.0.46.88 Android".freeze
  # What each app's own browser calls itself, and the phones' own browsers.
  INSIDE = [ INSTAGRAM, "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
             "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 Safari Line/14.10.0" ].freeze
  OUTSIDE = [ "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1",
              "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Safari/605.1.15",
              "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36" ].freeze

  def calls_itself(name) = page.driver.browser.execute_cdp("Network.setUserAgentOverride", userAgent: name)

  def with_google_and_apple
    was = ENV["APPLE_WEB_CLIENT_ID"]
    ENV["APPLE_WEB_CLIENT_ID"] = "web-apple"
    with_google { yield }
  ensure
    ENV["APPLE_WEB_CLIENT_ID"] = was
  end

  test "inside another app, such as Instagram, the sign-in says how to open the page in the phone's browser, and email works" do
    with_google_and_apple do
      INSIDE.zip(%w[Chrome Safari Safari]).each do |name, browser|
        calls_itself(name)
        open_page(BOOKING)
        first("a[href='#sign-in']").click
        assert_selector "#sign-in .web-outside", text: "choose to open this page in #{browser}"
        assert_no_selector "#google-sign-in, #apple-sign-in, #sign-in-new, .web-or"
      end
      execute_script("Object.defineProperty(navigator, 'clipboard', { value: undefined })")
      find("#outside-copy").click
      assert_selector "#outside-link a", text: BOOKING
      find("#sign-in summary").click
      find("#sign-in [name=email]").set(lisa.email)
      find("#sign-in [name=password]").set("correct-horse")
      next_page { find("#sign-in form [type=submit]").click }
      assert_link "Account"

      # A new tab may never open there.
      link = find("footer a", text: "Terms")
      execute_script("arguments[0].addEventListener('click', function (event) { event.preventDefault(); })", link)
      link.click
      assert_nil link["target"].presence
    end
  end

  test "in a phone's or computer's own browser both buttons stand, and Apple's says so when no window can open" do
    with_google_and_apple do
      OUTSIDE.each do |name|
        calls_itself(name)
        open_page(BOOKING)
        first("a[href='#sign-in']").click
        assert_selector "#google-sign-in"
        assert_selector "#apple-sign-in"
        assert_no_selector ".web-outside"
      end
      execute_script("window.open = function () { return null; }")
      find("#apple-sign-in").click
      assert_selector "#sign-in-error", text: "Apple's window didn't open."
    end
  end

  # Google says who pressed its button: Lisa, by her address.
  def with_google
    was = ENV["GOOGLE_WEB_CLIENT_ID"]
    ENV["GOOGLE_WEB_CLIENT_ID"] = "web-client"
    Identity::GoogleToken.stub(:verify, { uid: "g-lisa", email: lisa.email, name: "Lisa Moh", hd: nil }) { yield }
  ensure
    ENV["GOOGLE_WEB_CLIENT_ID"] = was
  end

  test "Google's button signs in on the page it is on, after her password the first time" do
    with_google do
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      press_place("#google-sign-in")
      assert_selector "#sign-in-error", text: "Enter its password once"
      assert_equal lisa.email, find("#sign-in [name=email]").value
      find("#sign-in [name=password]").set("correct-horse")
      next_page { find("#sign-in form [type=submit]").click }
      assert_link "Account"
      assert_equal "g-lisa", lisa.reload.google_uid

      page.driver.browser.manage.delete_all_cookies
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      next_page { press_place("#google-sign-in") }
      assert_link "Account"
      assert_current_path BOOKING
    end
  end

  test "while Google's sign-in waits the box is dimmed and sends nothing more, and no answer is said after a while" do
    with_google do
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      page.execute_script("var usual = AbortSignal.timeout; AbortSignal.timeout = function () { return usual.call(AbortSignal, 1500); };")
      between.hold = "POST /auth/google"
      press_place("#google-sign-in")
      assert_selector ".web-sign-in[aria-busy]"
      assert_equal "One moment", find("#web-sending", visible: :all).text(:all)
      page.execute_script("hicoachGoogle({ credential: 'x' })")
      assert_selector "#sign-in-error", text: "No answer yet. Check your connection, then try again."
      assert_no_selector ".web-sign-in[aria-busy]"
      assert_equal 1, times_sent("POST /auth/google")

      between.hold = nil
      press_place("#google-sign-in")
      assert_selector "#sign-in-error", text: "Enter its password once"
      assert_no_selector ".web-sign-in[aria-busy]"
    end
  end

  test "Google can't be reached: its button goes, the page says why, and the email row still signs in" do
    between.google_blocked = true
    with_google do
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      assert_selector "#sign-in-new", text: "Signing in with Google didn't load."
      assert_no_selector "#google-sign-in"
      sign_in_in_the_box(lisa)
    end
  end

  test "an ad blocker that puts empty scripts in the place of Google's and Apple's: their buttons go, and the page says why" do
    between.empty = true
    with_google_and_apple do
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      assert_selector "#sign-in-new", text: "Signing in with Google or Apple didn't load. Check your connection, or turn off your ad blocker"
      assert_no_selector "#google-sign-in, #apple-sign-in"
      sign_in_in_the_box(lisa)
    end
  end

  test "Google's and Apple's buttons pressed before their scripts are there say so" do
    with_google_and_apple do
      open_page(BOOKING)
      first("a[href='#sign-in']").click
      execute_script("document.querySelector('.g_id_signin').innerHTML = ''; delete window.AppleID")
      press_place("#google-sign-in")
      assert_selector "#sign-in-error", text: "Google's sign-in is still loading. Try again in a moment."
      find("#apple-sign-in").click
      assert_selector "#sign-in-error", text: "Apple's sign-in is still loading. Try again in a moment."
    end
  end

  test "a browser that blocks every cookie: the sign-in says that it can't work, and any other says nothing" do
    open_page("/home")
    assert_no_selector "#sign-in-error"
    assert_not_includes evaluate_script("document.cookie"), "cookies_work"
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument",
                                    source: "Object.defineProperty(document, 'cookie', { get: function () { return ''; }, set: function () {} })")
    open_page("/home")
    assert_selector "#sign-in-error", text: "Your browser blocks cookies, so you can't sign in."
  end

  # Fifteen seconds without the form pass in half a second.
  def hurry
    execute_script("var later = window.setTimeout; window.setTimeout = function (run, ms) { return later(run, ms === 15000 ? 500 : ms); }")
  end

  test "an ad blocker that puts an empty script in the place of Airwallex's: card, PayNow and the bank's step say so" do
    lisa_with_a_card
    with_paynow do |fake|
      between.empty = true
      page = package_page
      fake.needs_action = true
      open_page("/account/card")
      find("#card-start").click
      assert_selector "#card-error", text: Payments::PageBand::BLOCKED
      open_page(page)
      find("#paynow-start").click
      assert_selector "#paynow-error", text: Payments::PageBand::BLOCKED
      next_page { find("#buy-pay").click }
      find("#pay-start").click
      assert_selector "#pay-error", text: Payments::PageBand::BLOCKED

      # The blocker is off: the same button opens the form.
      between.empty = false
      find("#pay-start").click
      assert_selector "#bank-form"
      assert_no_selector "#pay-error"
    end
  end

  test "PayNow and the bank's step that never open give their button back, and a form that comes late is used once" do
    lisa_with_a_card
    with_paynow do |fake|
      page = package_page
      [ [ "paynow", "POST #{page}/paynow" ], [ "pay", "POST #{page}/setup" ] ].each do |id, asked|
        between.start
        open_page(page)
        if id == "pay"
          fake.needs_action = true
          next_page { find("#buy-pay").click }
        end
        hurry
        between.hold = asked
        find("##{id}-start").click
        assert_selector "##{id}-error", text: "This is taking too long to open."
        between.hold = nil
        find("##{id}-start:not([disabled])").click
        assert_selector "#bank-form"
        between.let_go
        assert_no_selector "##{id}-error"
        assert_no_selector "##{id}-start"
        assert_selector "#bank-form", count: 1
      end
      assert_equal 0, fake.captured.size
    end
  end

  test "a parent there for a child: opening Add a child switches Me off, once, unless they set it" do
    marcus = users(:marcus)
    marcus.update!(password: "correct-horse")
    give_card(marcus)
    signed_in(marcus)
    params = { starts_at: "2026-12-20T10:00:00+08:00", duration_minutes: 60, repeats: false, location_name: "Condo court",
               capacity: 4, min_students: 1, rates: (1..4).map { { students: _1, hourly_rate_cents: 6000 } } }
    group_class = GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call
    open_page("/g/#{group_class.display_code}")
    me = "[name=myself]"
    assert find(me, visible: :all).checked?
    find(".web-who-children summary").click
    assert_not find(me, visible: :all).checked?

    find("label", text: "Me, Marcus").click
    2.times { find(".web-who-children summary").click }
    assert find(me, visible: :all).checked?
  end

  test "a lesson link's place that was typed and not picked: Accept waits, and never books the place picked before" do
    lisa_with_a_card
    params = ActionController::Parameters.new(
      student: { new: true }, starts_at: "2026-12-17T08:00:00+08:00",
      duration_minutes: 60, repeats: false, place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    link = LessonLinks::Create.new(daniel, params, now: Time.current).call
    page = "/l/#{link.display_code}"
    with_places do
      open_page(page)
      find("#place-input").set("kallang tennis")
      assert_selector "#place-list button"
      click_button "Accept"
      assert_selector "#place-status", text: "Type the place, then pick it from the suggestions."
      assert_equal "kallang tennis", find("#place-input").value
      next_page { find("#place-list button").click }

      click_button "Change"
      find("#place-input").set("kallang riverside")
      click_button "Accept"
      assert_selector "#place-status", text: "Pick the place from the suggestions, or clear what you typed to keep Kallang Tennis Centre."
      assert_equal 0, times_sent("POST #{page}/confirm")

      find("#place-input").set("")
      next_page { click_button "Accept" }
      assert_text "Your lesson is booked"
      assert_equal "Kallang Tennis Centre", link.first_lesson.reload.location_name
    end
  end

  test "Enter in a box never books: a promo code shows its price first, on a lesson link and in a class nothing is sent" do
    PromoCode.create!(code: "SUMMER10", coach_profile: daniel, percent_off: 50)
    lisa_with_a_card
    open_page(BOOKING)
    fill_in_booking
    find("[name=repeat]", visible: :all).send_keys(:enter) # a tick box too: Space ticks it
    find("summary", text: "Promo code").click
    find("#book-promo").send_keys("summer10", :enter)
    assert_selector "[data-book-money-line]", text: "S$40 off with SUMMER10"
    assert_equal 0, times_sent("POST #{BOOKING}/book")

    params = ActionController::Parameters.new(
      student: { new: true }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    page = "/l/#{LessonLinks::Create.new(daniel, params, now: Time.current).call.display_code}"
    with_places do
      open_page(page)
      find("#place-input").set("kallang tennis")
      next_page { find("#place-list button").click }
      find("[name=location_detail]").send_keys("Court 3", :enter)
      assert_equal 0, times_sent("POST #{page}/confirm")
      next_page { click_button "Accept" }
      assert_text "Your lesson is booked"
    end

    params = { starts_at: "2026-12-20T10:00:00+08:00", duration_minutes: 60, repeats: false, location_name: "Condo court",
               capacity: 2, min_students: 1, rates: (1..2).map { { students: _1, hourly_rate_cents: 6000 } } }
    page = "/g/#{GroupClasses::Create.new(daniel, ActionController::Parameters.new(params), now: Time.current).call.display_code}"
    open_page(page)
    find(".web-who-children summary").click
    first("[name='child_names[]']").send_keys("Ben", :enter)
    assert_equal 0, times_sent("POST #{page}/join")

    first("[name='child_names[]']").set("")
    find("label:has([name='children[]'][value=Chloe])").click unless find("[name='children[]'][value=Chloe]", visible: :all).checked?
    find("label:has([name=myself])").click unless find("[name=myself]", visible: :all).checked?
    next_page { click_button "Join the class" }
    find("summary", text: GroupClasses::Page::WAIT_OTHERS_BUTTON).click
    find(".web-who-children summary").click if has_no_selector?("[name='child_names[]']", wait: 0)
    first("label:has([name=way])").click
    first("[name='child_birth_years[]']").select("2019")
    first("[name='child_names[]']").send_keys("Ben", :enter)
    next_page { click_button GroupClasses::Page::WAIT_BUTTON }
    assert_equal 1, times_sent("POST #{page}/wait")
  end

  test "a time keeps its am or pm on the same line, and a length its h, also in what is put on the page later" do
    open_page(BOOKING)
    apart = "document.body.innerText.match(/\\d ([ap]m|h|min)\\b/g)"
    assert_nil page.evaluate_script(apart)
    assert_includes page.evaluate_script("document.body.innerText"), "9:00\u00a0am"
    page.execute_script("document.querySelector('main').insertAdjacentHTML('beforeend', '<p>Moved to <b>5:30 pm</b>, 1 h</p>')")
    wait_until("the new time to be joined") { page.evaluate_script(apart).nil? }
    assert_includes page.evaluate_script("document.querySelector('main').innerText"), "5:30\u00a0pm, 1\u00a0h"
  end

  test "the booking page and a lesson's page say whose time it is, once, and only away from Singapore's time" do
    signed_in(lisa)
    [ BOOKING, "/home/lessons/#{lessons(:chloe_today).id}" ].each do |path|
      { "Europe/London" => 1, "Australia/Sydney" => 1, "Asia/Singapore" => 0, "Australia/Perth" => 0 }.each do |zone, times|
        page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)
        open_page(path)
        assert_text "Daniel"
        assert_selector "main p", text: "Times are Singapore time.", exact_text: true, count: times
      end
    end
  end

  test "a lesson link says beside When whose time it is, only away from Singapore's time" do
    params = ActionController::Parameters.new(student: { new: true }, starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: false,
                                              place_chosen_by: "coach", location_name: "Condo court", court_booker: "student")
    link = "/l/#{LessonLinks::Create.new(daniel, params, now: Time.current).call.display_code}"
    { "Europe/London" => "When, Singapore time", "Asia/Singapore" => "When" }.each do |zone, words|
      page.driver.browser.execute_cdp("Emulation.setTimezoneOverride", timezoneId: zone)
      open_page(link)
      assert_selector "dt", text: words, exact_text: true, count: 1
      assert_no_text "Times are Singapore time."
    end
  end

  test "the weather rule beside the money is only a coach's who counts the whole lesson, and a class's once one is picked" do
    CoachSport.where(coach_profile: daniel).update_all(class_rates: { "2" => 6000 })
    signed_in(lisa)
    open_page(BOOKING)
    assert_no_selector "[data-weather-for]", visible: :all
    daniel.update!(weather_step_minutes: WeatherReport::WHOLE_LESSON)
    open_page(BOOKING)
    assert_text "If weather stops a lesson once it has started, the whole lesson counts as played, so no credit comes back."
    assert_no_text "If weather stops a class"
    find("#book-class-size", visible: :all).select("A group class of up to 2")
    assert_text "If weather stops a class once it has started, the whole class counts as played, so the price stays the same."
    assert_no_text "If weather stops a lesson"
  end

  # A bucket on this computer (InBetween), so that the page itself sends its files there.
  class NearBucket < MediaStore::Fake
    def upload(key, **) = super.merge(url: "/stand-in/bucket/#{key}")
  end

  teardown { MediaStore.current = MediaStore::Fake.new }

  # Lisa's page to say what happened in Chloe's lesson, which has just ended.
  def disagree_page
    MediaStore.current = NearBucket.new
    travel_to t("2026-12-12 12:30")
    signed_in(lisa)
    "/home/lessons/#{lessons(:chloe_today).id}/disagree".tap { open_page(_1) }
  end

  def pick_files(*names, type: "application/pdf")
    execute_script(<<~JS, names, type)
      var picked = new DataTransfer(), input = document.getElementById("files-input"), type = arguments[1];
      arguments[0].forEach(function (name) { picked.items.add(new File(["%PDF-1.4"], name, { type: type })); });
      input.files = picked.files;
      input.dispatchEvent(new Event("change"));
    JS
  end

  def files_listed = all("#files-list li > span").map(&:text)

  test "files picked go up while Send waits, one can be taken out again, and only the ones left are sent" do
    path = disagree_page
    find("textarea[name=text]").set("Daniel left at 11:30.")
    between.hold = "POST #{path}/files"
    pick_files("court.pdf", "chat.pdf")
    assert_selector "button[type=submit][disabled]", text: "Uploading your files"
    assert_no_selector "#files-add"
    between.let_go
    assert_selector "button[type=submit]:not([disabled])", text: "Send"
    assert_equal %w[court.pdf chat.pdf], files_listed
    find("button[aria-label='Remove court.pdf']").click
    assert_equal %w[chat.pdf], files_listed
    next_page { find("form.web-sheet button[type=submit]").click }
    sent = lessons(:chloe_today).disagreement
    assert_equal [ "Daniel left at 11:30.", [ "chat.pdf" ] ], [ sent.reason, sent.files.map(&:name) ]
  end

  test "more files than fit, one of another kind and one that doesn't arrive are said, and none of them is listed" do
    path = disagree_page
    pick_files("notes.txt", type: "text/plain")
    assert_selector "#files-error", text: "Pick a JPG or PNG photo, or a PDF."
    assert_empty files_listed
    between.lose = "POST #{path}/files"
    pick_files("lost.pdf")
    assert_selector "#files-error", text: "lost.pdf didn't upload. Try again."
    assert_selector "button[type=submit]:not([disabled])", text: "Send"
    assert_empty files_listed

    pick_files(*(1..6).map { "#{_1}.pdf" })
    assert_selector "#files-error", text: "You can add up to 5 files."
    assert_selector "#files-list button", count: 5
    assert_equal (1..5).map { "#{_1}.pdf" }, files_listed
    # Full: the button to add more is away until one is taken out.
    assert_no_selector "#files-add"
    find("button[aria-label='Remove 3.pdf']").click
    assert_selector "#files-add"
    assert_no_selector "#files-error"
  end

  test "adding files to words already sent: Send with none picked sends nothing, and says what to pick" do
    path = disagree_page
    travel_to(t("2026-12-12 12:30"))
    Disagreements::Write.new(lessons(:chloe_today), user: lisa, side: "student", text: "Daniel left at 11:30.", now: Time.current).call
    open_page("#{path}/files")
    find("form.web-sheet button[type=submit]").click
    assert_selector "#files-error", text: "Pick a photo or PDF first."
    pick_files("court.pdf")
    assert_selector "#files-list button", count: 1
    next_page { find("form.web-sheet button[type=submit]").click }
    assert_equal [ "court.pdf" ], lessons(:chloe_today).disagreement.files.map(&:name)
  end

  test "words written about a lesson are still there after a reload" do
    disagree_page
    find("textarea[name=text]").set("Daniel left at 11:30.")
    next_page { page.driver.browser.navigate.refresh }
    assert_equal "Daniel left at 11:30.", find("textarea[name=text]").value
  end

  test "a message that comes while the chat is open is shown and said, and what is being typed stays" do
    chat = Chat::StudentChat.send!(daniel, lisa, "Is the court wet?", now: 1.minute.ago).conversation
    signed_in(lisa)
    open_page("/chat/daniel-reyes")
    find("#chat-text").set("I can come at")
    Chat::Post.new(chat, sender: users(:daniel), as: "coach", text: "It's dry now.").call
    # What the page does when it is looked at again.
    execute_script("document.dispatchEvent(new Event('visibilitychange'))")
    assert_selector ".web-msg-text", text: "It's dry now."
    said = -> { evaluate_script("document.getElementById('chat-arrived').textContent") }
    wait_until("the message said") { said.call.include?("It's dry now.") }
    assert_not_includes said.call, "Is the court wet?"
    assert_equal "I can come at", find("#chat-text").value

    # Blocked from the other side: the box to write in goes.
    Chat::Blocks.block(chat, "coach")
    next_page { execute_script("document.dispatchEvent(new Event('visibilitychange'))") }
    assert_no_selector "#chat-text"
  end

  test "another site's link in a chat opens only after a yes, which shows the address in full" do
    chat = Chat::StudentChat.send!(daniel, lisa, "Hello").conversation
    Chat::Post.new(chat, sender: users(:daniel), as: "coach", text: "Look at https://courts.example.sg/map?id=7").call
    signed_in(lisa)
    open_page("/chat/daniel-reyes")
    execute_script(<<~JS)
      window.asked = []; window.opened = [];
      window.confirm = function (words) { asked.push(words); return asked.length > 1; };
      document.addEventListener("click", function (e) { if (!e.defaultPrevented && e.target.closest("a[data-asks]")) opened.push(1); e.preventDefault(); });
    JS
    2.times { find("a[data-asks]").click }
    assert_equal [ "Open this link?\n\nhttps://courts.example.sg/map?id=7" ] * 2, evaluate_script("asked")
    assert_equal 1, evaluate_script("opened.length")
  end

  test "a wrong password in the pop-up opens it again by itself, with the reason and the email typed" do
    open_page(BOOKING)
    first("a[href='#sign-in']").click
    within("#sign-in") do
      find("summary").click if has_no_selector?("[name=email]", wait: 0)
      fill_in "email", with: lisa.email
      fill_in "password", with: "not-her-password"
    end
    next_page { find("#sign-in input[name=password]").send_keys(:enter) }
    assert_selector "#sign-in [role=alert]", text: "Email or password is not right."
    assert_equal lisa.email, find("#sign-in input[name=email]").value
  end

  test "a review only looked at shows what it says now after a reload, and one being written keeps its words" do
    lessons(:chloe_today).update!(starts_at: t("2026-12-12 06:00"), ends_at: t("2026-12-12 07:00"))
    review = Review.create!(author: lisa, coach_profile: daniel, stars: 5, words: "Patient with Chloe.")
    signed_in(lisa)
    open_page("/home/reviews/daniel-reyes")
    review.update!(words: "Patient, and on time.")
    next_page { page.driver.browser.navigate.refresh }
    assert_equal "Patient, and on time.", find("textarea[name=words]").value
    find("textarea[name=words]").set("Patient, on time and clear.")
    next_page { page.driver.browser.navigate.refresh }
    assert_equal "Patient, on time and clear.", find("textarea[name=words]").value
  end
end
