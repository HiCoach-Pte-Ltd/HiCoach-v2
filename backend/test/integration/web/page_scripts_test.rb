require "test_helper"
require "support/browser"

# What the web pages' own scripts do, in a real browser (test/support/browser.rb): where one of them stopped working, a
# person would pay twice, not know whether they paid, or lose what they picked and typed. What the server answers is in
# each page's own tests. Sat 12 Dec 2026, 8:45 am.
class WebPageScriptsTest < ActionDispatch::IntegrationTest
  BOOKING = "/daniel-reyes".freeze
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  UNCHECKED = Payments::PageBand::UNCHECKED
  CHECK_AGAIN = Payments::PageBand::CHECK_AGAIN

  setup do
    if Browser.path.nil?
      # GitHub's machines have Chrome: were it gone, these tests must not go quiet.
      ENV["CI"] ? flunk("There is no Chrome to run the pages' scripts in.") : skip("skipped: no Chrome")
    end
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: daniel, sport: sports(:tennis), hourly_rate_cents: 8000)
    CreditBatch.where(payer: lisa).update_all(expires_on: Date.new(2026, 12, 1))
    give_card(lisa)
    post "/auth/password", params: { email: lisa.email, password: "correct-horse" }
    signed_in = cookies.to_hash.transform_values { CGI.escape(_1) }
    reset!
    # As on the site: a page is refused once its sign-in has run out.
    ActionController::Base.allow_forgery_protection = true
    @browser = Browser.new(signed_in) do |method, path, headers, body|
      # The cookies are the browser's alone.
      reset!
      host! "localhost"
      process(method, path, params: body, headers: headers)
      [ response.status, response.headers.to_h, response.body ]
    end
  end

  teardown do
    @browser&.close
    ActionController::Base.allow_forgery_protection = false
  end

  attr_reader :browser

  def daniel = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def times_sent(path) = browser.sent.count([ "POST", path ])

  # Daniel's package of 10 hours for S$955, for Lisa. Gives its page's address.
  def package_page
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 95_500)
    "/p/#{PackageLink.create!(coach_profile: daniel, package: package, payer: lisa, learner: learners(:chloe)).display_code}"
  end

  # The form says it is done and HiCoach's answer to "is it paid?" is lost on the way. The block looks at the page
  # while it waits for the answer. Then the page asks again when told to, and only then goes on.
  def finish_with_a_lost_answer(id, path)
    browser.hold("POST", path)
    browser.lose("POST", path)
    browser.bank_says("success")
    browser.wait("the check with HiCoach") { times_sent(path) == 1 }
    yield if block_given?
    browser.let_go
    browser.wait_for("##{id}-error", UNCHECKED)
    browser.wait_for("##{id}-start", CHECK_AGAIN)
    yield :unchecked if block_given?
    browser.next_page { browser.press("##{id}-start") }
    assert_equal 2, times_sent(path)
  end

  test "a package the bank approved: the page says it is finishing, and an answer that is lost is asked for again, not paid again" do
    with_payments do |fake|
      fake.needs_action = true
      page = package_page
      browser.open(page)
      browser.next_page { browser.press("#buy-pay") }
      browser.press("#pay-start")
      fake.approve(browser.bank_form)
      finish_with_a_lost_answer("pay", "#{page}/pay") do |unchecked|
        browser.wait_for("#pay-lead", PackageLinks::Page::FINISHING) unless unchecked
        assert_not browser.shown?("#pay-not-now"), "no way out of a payment that may be made"
        assert_not browser.shown?("#pay-form"), "nothing to approve a second time"
        assert_equal unchecked.present?, browser.shown?("#pay-start")
      end
      assert_includes browser.words("main"), "Your package is bought"
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "a PayNow code that was paid: a lost answer is asked for again, and no second code is made" do
    with_paynow do |fake|
      page = package_page
      browser.open(page)
      browser.press("#paynow-start")
      pay_paynow(fake, browser.bank_form)
      assert_not browser.shown?("#buy-pay"), "one way to pay at a time"
      finish_with_a_lost_answer("paynow", "#{page}/pay")
      assert_includes browser.words("main"), "Your package is bought"
      assert_equal 1, times_sent("#{page}/paynow")
      assert_equal [ 95_500 ], fake.captured.map(&:last)
    end
  end

  test "a lesson's payment the bank approved: a lost answer is asked for again, and the money is held once" do
    with_payments do |fake|
      lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-15 10:00"), ends_at: t("2026-12-15 11:00"))
      page = "/account/pay/#{lesson.id}"
      browser.open(page)
      browser.press("#pay-start")
      fake.approve(browser.bank_form)
      finish_with_a_lost_answer("pay", page) { assert_not browser.shown?("#pay-form"), "nothing to approve a second time" }
      assert_equal 1, times_sent("#{page}/setup")
      assert_equal [ 8000 ], fake.held.map(&:last)
      assert_equal [ "held" ], lesson.card_payments.pluck(:status)
    end
  end

  test "Pay and Accept pressed twice send one payment and one answer" do
    CoachStudent.create!(coach_profile: daniel, payer: lisa, learner: learners(:chloe), joined_on: Date.new(2026, 9, 1))
    with_payments do |fake|
      params = ActionController::Parameters.new(student: { learner_id: learners(:chloe).id, payer_id: lisa.id }, starts_at: "2026-12-16T08:00:00+08:00",
                                                duration_minutes: 60, repeats: false, place_chosen_by: "coach", location_name: "Condo court",
                                                court_booker: "student")
      link = "/l/#{LessonLinks::Create.new(daniel, params, now: Time.current).call.display_code}"
      package = package_page
      [ [ package, "#{package}/buy", "#buy-pay" ], [ link, "#{link}/confirm", "#link-confirm [type=submit]" ] ].each do |page, path, button|
        browser.open(page)
        browser.next_page do
          browser.hold("POST", path)
          browser.press(button)
          browser.wait("the first press to be sent") { times_sent(path) == 1 }
          browser.press_again
          browser.let_go
        end
        assert_equal 1, times_sent(path)
      end
      assert_equal [ 95_500 ], fake.captured.map(&:last)
      assert_equal 1, Lesson.where(payer: lisa, status: "confirmed", starts_at: t("2026-12-16 08:00")).count
    end
  end

  # Picks Sunday 9 am every week for a new child, with a place and a note.
  def fill_in_booking
    browser.press("[data-day='day-2026-12-13']")
    [ "[name='times[]'][value='#{SUNDAY}']", "[name=repeat]", "[name=learner_id][value=new]" ].each { browser.press("label:has(#{_1})") }
    browser.type("#book-child-name", "Benjamin Moh")
    browser.type("#book-child-year", "2016")
    browser.type("#book-place", "Condo court, East Coast")
    browser.type("#book-note", "Backhand, please.")
  end

  def booking_filled_in
    [ *[ "[name='times[]'][value='#{SUNDAY}']", "[name=repeat]", "[name=learner_id][value=new]" ].map { browser.ticked?(_1) },
      *%w[#book-child-name #book-child-year #book-place #book-note].map { browser.value(_1) } ]
  end

  FILLED_IN = [ true, true, true, "Benjamin Moh", "2016", "Condo court, East Coast", "Backhand, please." ].freeze

  test "what is picked and typed on the booking page is still there after a reload, and gone at another visit" do
    browser.open(BOOKING)
    fill_in_booking
    browser.reload
    assert_equal FILLED_IN, booking_filled_in
    assert_includes browser.words("[data-book-picked]"), "9:00"

    browser.open("/home")
    browser.open(BOOKING)
    assert_not_includes booking_filled_in, "Backhand, please."
  end

  # The sign-in runs out while the form is being filled in: Book now opens the page signed out, saying so.
  def press_after_the_sign_in_ran_out
    browser.open(BOOKING)
    fill_in_booking
    browser.forget_sign_in
    browser.next_page { browser.press("[data-book-form] [type=submit]") }
    assert_includes browser.words(".web-out-of-date"), "nothing was sent"
    assert_not Learner.exists?(name: "Benjamin Moh")
  end

  def sign_in_on_the_page(user)
    browser.press("a[href='#sign-in']")
    browser.press("#sign-in summary") unless browser.shown?("#sign-in [name=email]")
    browser.type("#sign-in [name=email]", user.email)
    browser.type("#sign-in [name=password]", "correct-horse")
    browser.next_page { browser.press("#sign-in form [type=submit]") }
  end

  test "a sign-in that ran out loses nothing that was typed: signed in again, Book now sends it" do
    with_payments do |fake|
      press_after_the_sign_in_ran_out
      sign_in_on_the_page(lisa)
      assert_equal FILLED_IN, booking_filled_in
      browser.press("label:has([name=repeat])")
      browser.wait_for("[data-book-money-line]", "S$80 is held on your card")
      browser.next_page { browser.press("[data-book-form] [type=submit]") }
      asked = Lesson.find_by!(student_note_for_coach: "Backhand, please.")
      assert_equal [ "Benjamin Moh", t("2026-12-13 09:00"), [ 8000 ] ], [ asked.learner.name, asked.starts_at, fake.held.map(&:last) ]
    end
  end

  test "another account that signs in on the same tab sees nothing of what was typed" do
    press_after_the_sign_in_ran_out
    sign_in_on_the_page(users(:marcus))
    assert_not_includes browser.words("body"), "Lisa"
    booking_filled_in.zip(FILLED_IN) { |now, typed| assert_not_equal typed, now }
  end
end
