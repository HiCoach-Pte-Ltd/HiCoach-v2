require "test_helper"
require "support/browser_test"
require Rails.root.join("test/support/explore_world")

# What the scripts of Find a coach and of a coach's booking page do, in a real browser: what is picked last is what is
# shown and what is sent. What the server answers is in each page's own tests. Sat 12 Dec 2026, 8:45 am.
class WebBookingScriptsTest < BrowserTest
  include ExploreWorld

  BOOKING = "/daniel-reyes".freeze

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

  # The page's address, as the browser shows it.
  def address = evaluate_script("location.pathname + location.search")
  def shown_sports = all(".web-explore-filters [name=sport]", visible: :all).map { _1.find(:xpath, "..", visible: :all) }.select(&:visible?).map(&:text)
  def coach_names = all("ul[data-more-coaches-target=list] .web-explore-link").map(&:text)

  def day(date) = find("[data-day='day-#{date}']")
  def start(time, **) = find("[id^=day-] [name='times[]'][value='#{time}:00+08:00']", visible: :all, **)
  def tick(time) = start(time).find(:xpath, "..").click
  def length(minutes) = find(".web-lengths a[href*='length=#{minutes}#']").click
  def pick_custom(list, value) = find("#custom-#{list} option[value='#{value}']").select_option
  def picked = all("[data-book-picked-list] li").map(&:text)
  def money(words) = assert_selector("[data-book-money-line]", text: words)
  def book = next_page { find("[data-book-form] [type=submit]").click }
  # Whether the browser stops the form for want of this field, and says so beside it.
  def missing?(box) = evaluate_script("document.querySelector(arguments[0]).validity.valueMissing", box)
  def asked_for = Lesson.where(payer: lisa, created_via: "student_booking", status: "waiting_for_coach").order(:starts_at)
  def unfold(row) = find(".web-pick summary", text: row).click
  def says(row) = find("[data-book-row=#{row}]").text

  # Find a coach.

  test "a sport typed on Find a coach leaves the sports with those letters, and Enter shows the coaches of the only one left" do
    make_coach("Ada Low", rates: { "Tennis" => 8000, "Table Tennis" => 6000, "Padel" => 5000 })
    open_page("/explore")
    every = [ "Any sport", "Padel", "Table Tennis", "Tennis" ]
    assert_equal every, shown_sports.sort
    box = find(".web-explore-search")

    box.set("tennis")
    assert_equal [ "Table Tennis", "Tennis" ], shown_sports.sort - [ "Any sport" ]
    box.send_keys(:enter)
    assert_equal "/explore", address, "two are left, so none is picked"

    box.set("squash")
    assert_text "No sport matches that. Clear the box to see every sport."
    box.set("")
    assert_no_text "No sport matches that."
    assert_equal every, shown_sports.sort

    box.set("PAD")
    next_page { box.send_keys(:enter) }
    assert_equal "/explore?sport=padel", address
    find(".web-explore-search").set("table")
    assert_includes shown_sports, "Padel", "the sport picked stays in sight, as it is what is sent"
  end

  test "Find a coach sends only what is filled in, and no tags once the sport is Any sport again" do
    make_coach("Ada Low", tags: %w[kid_friendly])
    open_page("/explore")
    assert_no_text "Kid-friendly", exact: true
    find("label", text: "Tennis", exact_text: true).click
    find("label", text: "Kid-friendly", exact_text: true).click
    select "Tampines", from: "explore-area"
    next_page { click_button "Show coaches" }
    assert_equal "/explore?sport=tennis&tags=kid_friendly&area=tampines", address
    assert_equal "#explore-coaches", evaluate_script("location.hash")

    find("label", text: "Any sport", exact_text: true).click
    assert_no_selector ".web-explore-filters label", text: "Kid-friendly"
    next_page { click_button "Show coaches" }
    assert_equal "/explore?area=tampines", address
  end

  test "Show more coaches adds the next ones under those shown, with the filters, each coach once, until there are no more" do
    45.times { make_coach("Coach #{format('%02d', _1)}", tags: %w[kid_friendly]) }
    make_coach("Untagged Coach")
    open_page("/explore?sport=tennis&tags=kid_friendly")
    first = coach_names
    assert_equal 20, first.size

    between.hold = "GET /explore"
    find(".web-explore-more").click
    assert_selector ".web-explore-more", text: "Loading coaches…"
    find(".web-explore-more").click # pressed again while they come
    between.let_go
    assert_selector "ul[data-more-coaches-target=list] > li", count: 40
    assert_equal first, coach_names.first(20)
    assert_equal coach_names[20], evaluate_script("document.activeElement.textContent"), "the keyboard is at the first new one"
    assert_equal 2, times_sent("GET /explore"), "the page, and one time more"

    find(".web-explore-more", text: "Show more coaches").click
    assert_selector "ul[data-more-coaches-target=list] > li", count: 45
    assert_equal 45, coach_names.uniq.size
    assert_not_includes coach_names, "Untagged Coach"
    assert_no_selector ".web-explore-more"
  end

  test "Show more coaches opens the plain next page when the answer never comes" do
    25.times { make_coach("Coach #{format('%02d', _1)}") }
    open_page("/explore?sport=tennis")
    first = coach_names
    between.lose = "GET /explore"
    next_page { find(".web-explore-more").click }
    assert_equal "/explore?sport=tennis&page=2", address
    assert_equal 6, (coach_names - first).size, "the other five, and Daniel"
  end

  # The booking page: the length and the starts.

  test "another length changes the price and the starts in place, clears what was ticked and keeps the rest; that length is booked" do
    lisa_with_a_card
    open_page(BOOKING)
    day("2026-12-16").click
    tick("2026-12-16T17:00")
    unfold("Title and note")
    find("#book-note").set("Backhand, please.")
    assert_equal [ "Wed 16 Dec, 5:00 to 6:00 pm" ], picked

    execute_script("window.same = true")
    length(90)
    assert_selector ".web-book-price", text: "1 h 30 min, S$120"
    assert_selector ".web-lengths [aria-current]", text: "1 h 30 min"
    assert evaluate_script("window.same"), "the page wasn't opened again"
    assert_equal "#{BOOKING}?length=90", address
    assert_equal "true", day("2026-12-16")["aria-pressed"], "on the same day"
    assert_not start("2026-12-16T17:00").checked?
    assert_no_selector "[data-book-picked]"
    assert_equal "Backhand, please.", find("#book-note").value

    tick("2026-12-16T17:30")
    assert_equal [ "Wed 16 Dec, 5:30 to 7:00 pm" ], picked
    book
    assert_equal [ [ t("2026-12-16 17:30"), 90, "Backhand, please." ] ], asked_for.map { [ _1.starts_at, _1.duration_minutes, _1.student_note_for_coach ] }
  end

  test "the browser's Back goes back to the length before, with its price and its starts" do
    lisa_with_a_card
    open_page(BOOKING)
    length(30)
    assert_selector ".web-book-price", text: "30 min, S$40"
    length(120)
    assert_selector ".web-book-price", text: "2 h, S$160"

    execute_script("history.back()")
    assert_selector ".web-book-price", text: "30 min, S$40"
    assert_selector ".web-lengths [aria-current]", text: "30 min"
    execute_script("history.back()")
    assert_selector ".web-book-price", text: "1 h, S$80"
    assert_equal BOOKING, address
    day("2026-12-13").click
    tick("2026-12-13T09:00")
    book
    assert_equal [ 60 ], asked_for.map(&:duration_minutes)
  end

  test "of two lengths tapped quickly the last one is shown, whichever answer comes first" do
    lisa_with_a_card
    between.hold = "GET #{BOOKING}/times"
    open_page(BOOKING)
    length(120)
    length(30)
    between.let_go
    assert_selector ".web-lengths [aria-current]", text: "30 min"
    assert_selector ".web-book-price", text: "30 min, S$40"
    sleep 0.5 # the 2 h that was given up isn't put in after it
    assert_selector ".web-book-price", text: "30 min, S$40"
    assert_equal "30", find("[data-book-form] [name=length]", visible: :all).value
  end

  test "a start tapped signed out is ticked once they are signed in, on its day and at the length they had picked" do
    lisa.update!(password: "correct-horse")
    open_page(BOOKING)
    length(30)
    assert_selector ".web-book-price", text: "30 min, S$40"
    day("2026-12-16").click
    find("a[data-sign-in-for='2026-12-16T18:30:00+08:00']").click
    find("#sign-in summary").click if has_no_selector?("#sign-in [name=email]", wait: 0)
    find("#sign-in [name=email]").set(lisa.email)
    find("#sign-in [name=password]").set("correct-horse")
    next_page { find("#sign-in form [type=submit]").click }

    assert_selector ".web-lengths [aria-current]", text: "30 min"
    assert_equal [ "Wed 16 Dec, 6:30 to 7:00 pm" ], picked
    assert_equal "true", day("2026-12-16")["aria-pressed"]
  end

  test "starts that overlap one that is ticked can't be ticked, and what is picked is listed earliest first, once for each week" do
    lisa_with_a_card
    open_page(BOOKING)
    day("2026-12-23").click
    tick("2026-12-23T17:00")
    day("2026-12-16").click
    tick("2026-12-16T17:00")
    assert start("2026-12-16T17:30").disabled?
    assert_not start("2026-12-16T18:00").disabled?, "one can start as another ends"
    tick("2026-12-16T18:00")
    assert_equal [ "Wed 16 Dec, 5:00 to 6:00 pm", "Wed 16 Dec, 6:00 to 7:00 pm", "Wed 23 Dec, 5:00 to 6:00 pm" ], picked

    find("label:has([name=repeat])").click
    assert_equal [ "Every week from Wed 16 Dec, 5:00 to 6:00 pm", "Every week from Wed 16 Dec, 6:00 to 7:00 pm" ], picked,
                 "two Wednesdays at 5:00 pm are one weekly lesson"
    find("label:has([name=repeat])").click

    tick("2026-12-16T17:00")
    tick("2026-12-16T18:00")
    assert_not start("2026-12-16T17:30").disabled?
    assert_equal [ "Wed 23 Dec, 5:00 to 6:00 pm" ], picked
  end

  test "a 13th start can't be ticked, and one taken away makes room" do
    signed_in(lisa)
    open_page(BOOKING)
    free = %w[2026-12-14 2026-12-16 2026-12-21].flat_map { |date| %w[07:00 08:00 09:00 17:00 18:00 19:00].map { "#{date}T#{_1}" } }
    free = free.select { has_selector?("[id^=day-] [name='times[]'][value='#{_1}:00+08:00']", visible: :all, wait: 0) }
    assert_operator free.size, :>, 12
    free.first(12).each { |time| day(time.first(10)).click; tick(time) }
    assert_equal 12, picked.size
    assert start(free[12]).disabled?
    tick(free[11])
    assert_not start(free[12]).disabled?
  end

  test "tapping a start that is taken says when the coach isn't free" do
    signed_in(lisa)
    create_confirmed(learner: :james_wu, payer: users(:james_wu), starts_at: t("2026-12-16 18:00"), ends_at: t("2026-12-16 19:00"))
    open_page(BOOKING)
    day("2026-12-16").click
    find("#day-2026-12-16 [aria-label='6:00 pm, not free']").click
    assert_selector "#day-2026-12-16 [data-book-said]", text: "Daniel isn't free 6:00 to 7:00 pm."
  end

  # The details.

  test "each row says what is set as it is typed, and the button says who it is for" do
    signed_in(lisa)
    open_page(BOOKING)
    day("2026-12-16").click
    tick("2026-12-16T17:00")
    assert_equal [ "Agree with Daniel", "Not sure yet", "Add" ], %w[place court note].map { says(_1) }
    unfold("Place")
    find("#book-place").set("Condo court")
    unfold("Court booking")
    find("label", text: "I book the court").click
    unfold("Title and note")
    find("#book-title").set("Serve")
    find("#book-note").set("Backhand, please.")
    assert_equal [ "Condo court", "I book the court", "Serve, Backhand, please." ], %w[place court note].map { says(_1) }

    find("label:has([name=learner_id][value=''])").click
    assert_selector "[data-book-picked]", text: "Picked for me"
    assert_no_selector "#book-child-name"
    find("label:has([name=learner_id][value=new])").click
    assert_selector "[data-book-picked]", text: "Picked for a new child"
    assert_equal [ true, true ], %w[#book-child-name #book-child-year].map { missing?(_1) }, "Book now waits for them"
    find("#book-child-name").set("Benjamin Moh")
    find("#book-child-year").select("2016")
    book
    assert_equal [ [ "Benjamin Moh", "Serve", "Condo court", "student" ] ], asked_for.map { [ _1.learner.name, _1.title, _1.location_name, _1.court_booker ] }
  end

  test "the money line is about what is picked now, also when an earlier answer comes later, and that amount is what is sent" do
    with_payments do |fake|
      lisa_with_a_card
      open_page(BOOKING)
      day("2026-12-13").click
      asked = times_sent("GET #{BOOKING}/money")
      between.hold = "GET #{BOOKING}/money"
      tick("2026-12-13T09:00")
      wait_until("the line for one lesson") { times_sent("GET #{BOOKING}/money") > asked }
      between.hold = nil
      tick("2026-12-13T07:00")
      money("S$160 is held on your card")
      between.let_go
      sleep 0.5
      money("S$160 is held on your card")
      assert_equal "16000", find("[name=shown_cents]", visible: :all).value
      book
      assert_equal [ 8000, 8000 ], fake.held.map(&:last)
    end
  end

  test "while the line for what is picked can't be had it says the general one, and no old amount is sent" do
    with_payments do
      lisa_with_a_card
      open_page(BOOKING)
      day("2026-12-13").click
      tick("2026-12-13T09:00")
      money("S$80 is held on your card")
      between.hold = "GET #{BOOKING}/money"
      length(30)
      money("The price of a lesson in the next 6 days is held on your card") # nothing is ticked at this length yet
      between.let_go
      between.hold = nil
      tick("2026-12-13T09:00")
      money("S$40 is held on your card")
      between.lose = "GET #{BOOKING}/money"
      tick("2026-12-13T07:00")
      money("The price of a lesson in the next 6 days is held on your card")
      assert_equal "", find("[name=shown_cents]", visible: :all).value
    end
  end

  test "Set a custom time takes along what was filled in, for the day that is open, and Change the time does too" do
    lisa_with_a_card
    open_page(BOOKING)
    day("2026-12-16").click
    unfold("Title and note")
    find("#book-note").set("Backhand, please.")
    next_page { click_link "Set a custom time" }
    assert_equal "2026-12-16", find("#custom-day").value

    pick_custom(:starts, "06:00")
    assert_selector "[data-part=sum]", text: "Wed 16 Dec, 6:00 to 7:00"
    next_page { click_button "Next" }
    assert_equal "Backhand, please.", find("#book-note", visible: :all).value
    find("label:has([name=learner_id][value=''])").click
    next_page { click_link "Change the time" }
    pick_custom(:ends, 75)
    assert_selector "[data-part=sum]", text: "1 h 15 min"
    next_page { click_button "Next" }
    assert find("[name=learner_id][value='']", visible: :all).checked?
    book
    assert_equal [ [ t("2026-12-16 06:00"), 75, "Backhand, please.", "Lisa Moh" ] ],
                 asked_for.map { [ _1.starts_at, _1.duration_minutes, _1.student_note_for_coach, _1.learner.name ] }
  end

  test "the custom time says at once whether the coach is free, and Next waits for that" do
    signed_in(lisa)
    create_confirmed(learner: :james_wu, payer: users(:james_wu), starts_at: t("2026-12-16 18:00"), ends_at: t("2026-12-16 19:00"))
    open_page("#{BOOKING}/custom?day=2026-12-16&starts=06:00&minutes=60")
    assert_text "Daniel has nothing on then."

    between.hold = "GET #{BOOKING}/custom/check"
    pick_custom(:starts, "18:15")
    assert_button "Next", disabled: true
    between.let_go
    assert_text "Daniel isn't free 6:15 to 7:15 pm."
    assert_button "Next", disabled: true
    pick_custom(:starts, "19:00")
    assert_text "Daniel has nothing on then."
    assert_button "Next", disabled: false
    assert_equal "7:30 pm", find("#custom-ends").first("option").text, "the ends are for the new start"
  end

  test "a custom time that can't be checked says so and Next still goes on" do
    signed_in(lisa)
    open_page("#{BOOKING}/custom?day=2026-12-16&starts=06:00&minutes=60")
    between.lose = "GET #{BOOKING}/custom/check"
    pick_custom(:starts, "06:15")
    assert_text "This time couldn't be checked here. Press Next and it is checked then."
    assert_button "Next", disabled: false
    next_page { click_button "Next" }
    assert_text "Wed 16 Dec, 6:15 to 7:15 am"
  end

  # The place.

  test "a place typed and not picked isn't sent, and changing the words of a picked one takes it and its charge away" do
    home = Place.create!(google_place_id: "ChIJhome00", address: "1 Home Rd, Singapore")
    daniel.update!(surcharge_tiers: [ { "km" => 5, "cents" => 3000 } ], trips_start_from: "1 Home Rd", trips_start_place: home)
    with_payments do
      lisa_with_a_card
      with_places do
        with_trips do
          open_page(BOOKING)
          day("2026-12-13").click
          tick("2026-12-13T09:00")
          money("S$80 is held on your card")
          unfold("Place")
          find("#book-place").set("kallang tennis")
          find(".web-place-option", text: "Kallang Tennis Centre").click
          money("S$110 is held on your card")
          assert_selector "#book-place-charge", text: "S$30"

          find("#book-place").send_keys(" 2")
          money("S$80 is held on your card")
          assert_no_selector "#book-place-charge"
          find("[data-book-form] [type=submit]").click
          assert_text "Pick the place from the suggestions, or leave the box empty."
          assert_equal 0, times_sent("POST #{BOOKING}/book")

          find("#book-place").set("")
          book
          assert_equal [ [ nil, 0 ] ], asked_for.map { [ _1.location_name, _1.surcharge_cents ] }
        end
      end
    end
  end

  test "once place search stops working, the place is typed and booked as it is" do
    signed_in(lisa)
    with_places do |places|
      open_page(BOOKING)
      day("2026-12-13").click
      tick("2026-12-13T09:00")
      unfold("Place")
      find("#book-place").set("nowhere at all")
      assert_text "No places found. Try the name of the court, condo or street."
      places.down = true
      find("#book-place").set("Condo court, East Coast")
      assert_text Copy.refusal("places_unavailable")
      book
      assert_equal [ "Condo court, East Coast" ], asked_for.map(&:location_name)
    end
  end

  test "a group class needs its place: the row opens and says so, and nothing is sent without one" do
    CoachSport.where(coach_profile: daniel).update_all(class_rates: { "2" => 6000 })
    signed_in(lisa)
    open_page(BOOKING)
    day("2026-12-16").click
    tick("2026-12-16T17:00")
    select "A group class of up to 2", from: "book-class-size"
    assert_equal "Needed for a class", says("place")
    assert_text "A group class needs a place, so your friends know where to go."
    unfold("Place")
    find("[data-book-form] [type=submit]").click
    assert_selector "details[open] #book-place"
    assert missing?("#book-place")
    assert_equal 0, times_sent("POST #{BOOKING}/book")

    select "Just one student", from: "book-class-size"
    assert_equal "Agree with Daniel", says("place")
    book
    assert_equal 1, asked_for.count
  end

  # A lesson link that leaves the place to a new student.

  def link_for_a_new_student
    params = ActionController::Parameters.new(
      student: { new: true, for_child: true }, starts_at: "2026-12-17T08:00:00+08:00", duration_minutes: 60, repeats: false,
      place_chosen_by: "student", location_name: "", court_booker: "student"
    )
    LessonLinks::Create.new(daniel, params, now: Time.current).call
  end

  test "a place picked on a lesson link opens the page again with the name, the birth year and the court as they were typed" do
    signed_in(lisa)
    link = link_for_a_new_student
    with_places do
      open_page("/l/#{link.display_code}")
      find("[name=learner_name]").set("Benjamin Moh")
      find("[name=birth_year]").select("2016")
      find("#link-confirm [name=location_detail]").set("Court 3")
      find("#place-input").set("kallang tennis")
      next_page { find("#place-list button").click }

      assert_selector ".web-place-name", text: "Kallang Tennis Centre"
      assert_equal [ "Benjamin Moh", "2016", "Court 3" ], %w[learner_name birth_year location_detail].map { find("#link-confirm [name=#{_1}]").value }
      next_page { click_button "Accept" }
      assert_text "Your lesson is booked"
      assert_equal [ "Benjamin Moh", "Kallang Tennis Centre", "Court 3" ], link.first_lesson.reload.then { [ _1.learner.name, _1.location_name, _1.location_detail ] }
    end
  end

  test "once place search stops working on a lesson link, the place is typed there and accepted as it is" do
    signed_in(lisa)
    link = link_for_a_new_student
    with_places do |places|
      open_page("/l/#{link.display_code}")
      find("[name=learner_name]").set("Benjamin Moh")
      find("[name=birth_year]").select("2016")
      places.down = true
      find("#place-input").set("Condo court, East Coast")
      assert_text Copy.refusal("places_unavailable")
      next_page { click_button "Accept" }
      assert_text "Your lesson is booked"
      assert_equal "Condo court, East Coast", link.first_lesson.reload.location_name
    end
  end

  # The coach at the top.

  test "the badge's line opens and closes with a tap, and with Escape or a tap beside it" do
    daniel.update!(id_checked_at: Time.current, verified_at: Time.current)
    open_page(BOOKING)
    badge = find("[data-book-badge]")
    open = -> { badge["aria-expanded"] }
    badge.click
    assert_equal "true", open.call
    badge.click
    assert_equal "false", open.call
    badge.click
    press_escape = -> { page.driver.browser.action.send_keys(:escape).perform }
    press_escape.call
    assert_equal "false", open.call
    badge.click
    find("h1").click
    assert_equal "false", open.call
  end
end
