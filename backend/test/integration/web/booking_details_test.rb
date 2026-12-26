require "test_helper"

# The booking page's details step (spec, "Simpler booking screens", 11 Dec 2026): "Place", "Court
# booking" and "Note" as three rows that show what is set and open when tapped, and one line about the
# money above "Book now", which the page asks GET /daniel-reyes/money for as starts are picked. The
# card part shows only when the price is held at booking: a lesson in the next 6 days that credit
# doesn't cover. Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$80 an hour; Lisa pays for Chloe.
class WebBookingDetailsTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  MONEY = "#{PAGE}/money".freeze
  FREE = "Free to cancel until 24 hours before.".freeze
  # Taken out of what `line` returns; the test after it says when it is there.
  ACCEPT = "Daniel has to accept first. ".freeze
  # Inside the 6 days: Sun 13 Dec and Wed 16 Dec. After them: Wed 23 Dec.
  SUNDAY = "2026-12-13T09:00:00+08:00".freeze
  WEDNESDAY = "2026-12-16T07:00:00+08:00".freeze
  NEXT_WEDNESDAY = "2026-12-23T07:00:00+08:00".freeze

  setup { CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000) }

  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)

  def sign_in_as_lisa
    post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: PAGE }
  end

  # What the line says for the form as sent.
  def line(params = {})
    at_sample_time { get MONEY, params: params }
    assert_response :ok
    @accept_said = css_select("[data-book-money-line]").sole.text.include?(ACCEPT)
    css_select("[data-book-money-line]").sole.text.sub(ACCEPT, "")
  end

  def with_credit(minutes) = "#{Copy.duration(minutes)} of your credit is used."
  def held(cents) = "#{Copy.money(cents)} is held on your card, not taken. #{FREE}"

  test "the details are three rows that say what is set, with the fields they always had" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    rows = css_select("details.web-pick summary").map { |summary| summary.css("span").map(&:text) }
    assert_equal [ [ "Place", "Agree with Daniel" ], [ "Court booking", "Not sure yet" ], [ "Title and note", "Add" ] ], rows
    assert_equal "Needed for a class", css_select('[data-book-row="place"]').sole["data-needed"]
    assert_select '[data-place-for="class"][hidden]', text: "A group class needs a place, so your friends know where to go."
    [ %(name="location_name"), %(name="location_detail"), %(name="court_booker" value="coach"), %(name="note" rows="3" maxlength="300") ]
      .each { assert_includes response.body, _1 }
    # Payments are off here: nothing is held, so the line is only the cancelling.
    assert_equal FREE, css_select("[data-book-money-line]").sole.text
    assert_equal FREE, css_select("[data-book-form]").sole["data-money-general"]
    # The green box and the sentences the one line replaces are gone from the form.
    assert_empty css_select("[data-book-form] .web-note")
    [ "Rescheduling is always free", "Your lesson is booked once Daniel accepts", "held on your card when you ask" ]
      .each { assert_not_includes response.body, _1 }
  end

  test "above Book now it says that the coach has to accept first, once a time is picked and unless the line says so already" do
    at_sample_time { sign_in_as_lisa }
    asked = ->(**params) { line(params).then { @accept_said } }
    assert asked.(times: [ SUNDAY ])
    assert asked.(times: [ SUNDAY ], repeat: "1")
    assert_not asked.(), "nothing picked yet"
    with_payments { assert_not asked.(times: [ "2026-12-12T17:00:00+08:00" ]), "once Daniel accepts, you pay for it" }
  end

  test "while payments are off nothing is held, so the line is only the cancelling" do
    at_sample_time { sign_in_as_lisa }
    assert_equal FREE, line(times: [ SUNDAY ])
  end

  # Seen in a browser, 23 Dec 2026: someone with 10 h of credit read that the price is held on the card.
  test "with credit and nothing picked, only what the credit doesn't cover is held" do
    with_payments do
      at_sample_time { sign_in_as_lisa }
      give_credit(users(:lisa), 60)
      assert_equal "What your credit doesn't cover of a lesson in the next 6 days is held on your card, not taken. #{FREE}", line
    end
  end

  test "a child who is away, or has a lesson with another coach then, is said first, and Lisa can still book" do
    GuardianLink.create!(parent: lisa, learner: learners(:chloe))
    StudentHoliday.create!(learner: learners(:chloe), set_by: lisa, starts_on: "2026-12-13", ends_on: "2026-12-14")
    create_confirmed(learner: :chloe, coach_profile: coach_profiles(:mei), payer: lisa, starts_at: t("2026-12-16 07:30"), ends_at: t("2026-12-16 08:30"))
    at_sample_time { sign_in_as_lisa }
    asked = { times: [ SUNDAY, WEDNESDAY ], learner_id: learners(:chloe).id }
    assert_equal "Chloe is away 13 to 14 Dec. Chloe also has a lesson with Mei on Wed 16 Dec, 7:30 am. #{FREE}", line(asked)
    assert_equal FREE, line(asked.merge(times: [ NEXT_WEDNESDAY ]))
    assert_equal FREE, line(asked.except(:learner_id)), "Lisa's own lesson"
    assert_difference("Lesson.where(status: 'waiting_for_coach').count", 2) { at_sample_time { post "#{PAGE}/book", params: asked } }
  end

  test "a lesson in the next 6 days says what is held, and it is what booking holds" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      assert_equal "The price of a lesson in the next 6 days is held on your card, not taken. #{FREE}", line, "nothing picked yet"
      assert_equal held(8000), line(times: [ SUNDAY ])
      assert_equal held(12_000), line(times: [ WEDNESDAY ], length: "90")
      later = ->(cents) { "#{Copy.money(cents)} is paid by card. #{FREE}" }
      assert_equal later.(8000), line(times: [ NEXT_WEDNESDAY ]), "after the 6 days nothing is held at booking"
      assert_equal later.(9500), line(times: [ NEXT_WEDNESDAY ], place_ticket: "picked", place_charge_cents: "1500"), "with the distance charge shown"
      assert_equal "S$80 a lesson. #{FREE}", line(times: [ NEXT_WEDNESDAY ], repeat: "1"), "a weekly request has its price already"
      assert_equal held(16_000), line(times: [ SUNDAY, WEDNESDAY ])
      assert_equal "S$240 is paid by card: S$160 of it is held now, not taken. #{FREE}", line(times: [ SUNDAY, WEDNESDAY, NEXT_WEDNESDAY ]),
                   "one more than 6 days away is said too"
      assert_equal "S$80 a lesson. #{FREE}", line(times: [ SUNDAY ], repeat: "1"), "a weekly request is held once Daniel accepts"
      assert_equal held(9500), line(times: [ SUNDAY ], place_ticket: "picked", place_charge_cents: "1500"), "with the distance charge shown"
      assert_equal "S$95 a lesson. #{FREE}", line(times: [ SUNDAY ], repeat: "1", place_ticket: "picked", place_charge_cents: "1500"),
                   "each weekly lesson costs the distance charge too"

      at_sample_time { post "#{PAGE}/book", params: { times: [ SUNDAY, WEDNESDAY, NEXT_WEDNESDAY ] } }
      assert_equal 16_000, CardPayment.where(payer: lisa).sum(:amount_cents)
    end
  end

  test "the promo code row shows for one of HiCoach's own codes too, and not while no code runs" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_select "input#book-promo", count: 0

    PromoCode.create!(code: "MEIONLY", percent_off: 50, only_coach_ids: [ coach_profiles(:mei).id ])
    at_sample_time { get PAGE }
    assert_select "input#book-promo", count: 0, text: nil

    PromoCode.create!(code: "HICOACH50", percent_off: 50)
    at_sample_time { get PAGE }
    assert_select "input#book-promo"
  end

  # Spec, "Promo codes" (slice 11, piece 13): the row shows only while the coach or HiCoach has a code running.
  test "with several sports, the line is about the one picked, and each price says whose it is" do
    badminton = Sport.create!(name: "Badminton")
    CoachSport.create!(coach_profile: coach, sport: badminton, hourly_rate_cents: 5000)
    with_payments do
      sign_in_as_lisa
      assert_equal [ held(8000), held(5000) ], [ sports(:tennis), badminton ].map { line(times: [ SUNDAY ], sport_id: _1.id) }
    end
    at_sample_time do
      get PAGE, params: { length: "90" }
      assert_equal [ "Badminton: 1 h 30 min, S$75", "Tennis: 1 h 30 min, S$120" ], css_select(".web-book-price").map { _1.text.squish }
      get "#{PAGE}/custom", params: { day: "2026-12-18", starts: "06:00", minutes: "75" }
      assert_equal "With Daniel", css_select(".web-head-line").sole.text
      assert_equal [ "Badminton: 1 h 15 min, S$62.50", "Tennis: 1 h 15 min, S$100" ], css_select("[data-part=sum] .web-hint").map(&:text)
    end
  end

  test "a promo code: its row, what it takes off above the button, and the lesson booked with it" do
    code = PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        get PAGE
      end
      assert_equal [ "Promo code", "Add" ], css_select("details.web-pick summary").last.css("span").map(&:text)
      assert_select "label[for=book-promo]", "Promo code"
      assert_select "input#book-promo[name=promo_code][aria-describedby=book-promo-hint]"

      assert_equal "This lesson is S$40 (S$40 off with SUMMER10). #{held(4000)}", line(times: [ SUNDAY ], promo_code: "summer10")
      assert_equal "This lesson is S$40 (S$40 off with SUMMER10). S$40 is paid by card. #{FREE}", line(times: [ NEXT_WEDNESDAY ], promo_code: "summer10")
      assert_equal "Your first lesson is S$40 (S$40 off with SUMMER10). A code comes off one lesson. #{held(12_000)}",
                   line(times: [ SUNDAY, WEDNESDAY ], promo_code: "SUMMER10")
      assert_equal "NOPE isn't a code we know. Check the spelling. #{held(8000)}", line(times: [ SUNDAY ], promo_code: "nope")
      assert_equal "The first lesson is S$40 (S$40 off with SUMMER10). After that, S$80 a lesson. #{FREE}",
                   line(times: [ SUNDAY ], repeat: "1", promo_code: "SUMMER10"), "the price is said once"
      assert_equal held(8000), line(times: [ SUNDAY ], promo_code: " "), "no code typed"
      assert_equal 0, PromoCodeUse.count, "asking about the money counts nothing"

      at_sample_time { post "#{PAGE}/book", params: { times: [ SUNDAY ], promo_code: "nope" } }
      assert_redirected_to "#{PAGE}#book-promo"
      assert_equal "NOPE isn't a code we know. Check the spelling.", flash[:book_error]
      assert_equal "nope", flash[:book_kept]["promo_code"], "the page puts the code back to fix"
      assert_equal 0, Lesson.where(payer: lisa, status: "waiting_for_coach").count
      at_sample_time { follow_redirect! }
      assert_equal "NOPE isn't a code we know. Check the spelling.", css_select("details.web-pick[open] #book-error").sole.text
      assert_equal %w[true book-error], css_select("#book-promo").sole.then { [ _1["aria-invalid"], _1["aria-describedby"] ] }

      at_sample_time { post "#{PAGE}/book", params: { times: [ SUNDAY ], promo_code: "summer10" } }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_equal [ code, 4000 ], [ lesson.promo_code, CardPayment.find_by!(lesson: lesson).amount_cents ]
      at_sample_time { get "/home/lessons/#{lesson.id}" }
      assert_includes response.body, "S$40 (S$40 off with SUMMER10)"
    end
  end

  test "with no code of the coach's running, the form has no promo code row" do
    PromoCode.create!(code: "OLDCODE", coach_profile: coach, percent_off: 50, stopped_at: t("2026-12-01 10:00"))
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    assert_select "#book-promo", count: 0
  end

  test "a request that uses up a package says it renews, and the card then pays that once the coach accepts" do
    with_payments do |airwallex|
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: Time.current, auto_renew: true).call
      end
      airwallex.captured.clear
      bought = package.package_purchases.sole
      bought.credit_batch.update!(minutes: 60)
      renews = "This uses the last of your package's credit, so it renews once Daniel accepts: S$160 is then taken from your card."
      assert_equal "Paid with your credit. #{FREE} #{renews}", line(times: [ SUNDAY ])
      assert_equal "#{with_credit(60)} #{held(4000)} #{renews} The new credit then pays for the other 30 min, in place of your card.",
                   line(times: [ WEDNESDAY ], length: "90"), "credit covers a part"
      weekly = "Your package renews each time its credit is used up. Booking the first 3 weekly lessons renews it twice: 2 x S$160 is then taken from your card." # Daniel is away on Sun 27 Dec
      assert_equal "Paid with your credit, and by card if the credit runs out: S$80 a lesson. #{FREE} #{weekly}", line(times: [ SUNDAY ], repeat: "1")
      bought.credit_batch.update!(minutes: 120)
      once = "Paid with your credit, and by card if the credit runs out: S$80 a lesson. #{FREE} Your package renews each time its credit is used up: S$160 is then taken from your card."
      assert_equal once, line(times: [ SUNDAY ], repeat: "1"), "its later weeks use up the rest"
      assert_equal "Paid with your credit. #{FREE}", line(times: [ SUNDAY ]), "an hour is left"
      bought.credit_batch.update!(minutes: 60)
      StudentHoliday.create!(learner: learners(:chloe), set_by: lisa, starts_on: "2026-12-20", ends_on: "2026-12-20")
      assert_includes line(times: [ SUNDAY ], repeat: "1"), "the first 3 weekly lessons"
      assert_equal once, line(times: [ SUNDAY ], repeat: "1", learner_id: learners(:chloe).id), "Chloe is away on Sun 20 Dec, so there are 2"

      bought.update!(auto_renew: false)
      assert_equal "Paid with your credit. #{FREE}", line(times: [ SUNDAY ]), "not set to renew"
      bought.update!(auto_renew: true)
      package.update!(price_cents: 17_000)
      assert_equal "Paid with your credit. #{FREE}", line(times: [ SUNDAY ]), "a raised price is asked about first"
      package.update!(price_cents: 16_000)
      other = give_credit(lisa, 60, expires_on: Date.new(2027, 1, 1))
      assert_equal "Paid with your credit. #{FREE}", line(times: [ SUNDAY ]), "other credit that expires first pays"
      other.destroy!

      at_sample_time do
        perform_enqueued_jobs(only: RenewPackageJob) { post "#{PAGE}/book", params: { times: [ SUNDAY ] } }
        assert_empty airwallex.captured, "nothing until he accepts"
        lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
        perform_enqueued_jobs(only: RenewPackageJob) { post "/api/v1/coach/bookings/#{lesson.id}/accept", headers: auth(:daniel) }
      end
      assert_equal [ 16_000 ], airwallex.captured.map(&:last)
    end
  end

  test "the credit of a package that renews pays the part of the lesson that the card was to pay, as the page said" do
    with_payments do |airwallex|
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: Time.current, auto_renew: true).call
        package.package_purchases.sole.credit_batch.update!(minutes: 60)
      end
      assert_includes line(times: [ WEDNESDAY ], length: "90"), "The new credit then pays for the other 30 min, in place of your card."
      at_sample_time do
        airwallex.captured.clear
        perform_enqueued_jobs(only: RenewPackageJob) do
          post "#{PAGE}/book", params: { times: [ WEDNESDAY ], length: "90" }
          post "/api/v1/coach/bookings/#{Lesson.find_by!(payer: lisa, status: "waiting_for_coach").id}/accept", headers: auth(:daniel)
        end
        CardHoldsJob.perform_now
        lesson = Lesson.where(payer: lisa, status: "confirmed").find_by!(starts_at: WEDNESDAY)
        assert_equal [ 90, 0 ], [ lesson.reserved_credit_minutes, Lessons::Payment.new(lesson, now: Time.current).card_cents ]
        assert_equal [ 16_000 ], airwallex.captured.map(&:last), "only the package"
        assert_equal 90, package.package_purchases.where.not(renewed_from_id: nil).sole.credit_batch.left_minutes
      end
    end
  end

  test "a promo code that takes off all that credit leaves: the renewed package pays nothing of the lesson, and none is promised" do
    with_payments do
      package = Package.create!(coach_profile: coach, sport: sports(:tennis), hours: 2, price_cents: 16_000)
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        Packages::Buy.new(PackageLink.create!(coach_profile: coach, package: package), lisa, now: Time.current, auto_renew: true).call
        package.package_purchases.sole.credit_batch.update!(minutes: 60)
      end
      PromoCode.create!(code: "FREEONE", coach_profile: coach, percent_off: 100)
      PromoCode.create!(code: "HALFOFF", coach_profile: coach, percent_off: 50)
      asked = { times: [ WEDNESDAY ], length: "90" }
      assert_match(/S\$160 is then taken from your card\.\z/, line(**asked, promo_code: "FREEONE"))
      assert_includes line(**asked, promo_code: "HALFOFF"), "The new credit then pays for the other 30 min, in place of your card."

      at_sample_time do
        perform_enqueued_jobs(only: RenewPackageJob) do
          post "#{PAGE}/book", params: { **asked, promo_code: "FREEONE" }
          post "/api/v1/coach/bookings/#{Lesson.find_by!(payer: lisa, status: "waiting_for_coach").id}/accept", headers: auth(:daniel)
        end
      end
      assert_equal 60, Lesson.where(payer: lisa, status: "confirmed").find_by!(starts_at: WEDNESDAY).reserved_credit_minutes
      assert_equal 120, package.package_purchases.where.not(renewed_from_id: nil).sole.credit_batch.left_minutes
    end
  end

  test "credit pays first, the earliest lesson first, as booking takes it" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      give_credit(lisa, 60)
      assert_equal "Paid with your credit. #{FREE}", line(times: [ SUNDAY ]), "credit covers it"
      assert_equal "Paid with your credit. #{FREE}", line(times: [ NEXT_WEDNESDAY ]), "also when no hold would be due yet"
      assert_equal "Paid with your credit, and by card if the credit runs out: S$80 a lesson. #{FREE}", line(times: [ SUNDAY ], repeat: "1"), "the card may pay for later weeks"
      assert_equal "S$120 a lesson. #{FREE}", line(times: [ WEDNESDAY ], repeat: "1", length: "90"), "credit covers only a part of the first"
      assert_equal "NOSUCH isn't a code we know. Check the spelling. #{with_credit(60)} #{FREE}", line(times: [ SUNDAY ], promo_code: "NOSUCH")
      PromoCode.create!(code: "HALF50", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
      PromoCode.create!(code: "FREE100", coach_profile: coach, percent_off: 100, weekly_weeks: 1)
      assert_equal "This lesson is S$20 (S$20 off with HALF50). #{with_credit(60)} #{held(2000)}",
                   line(times: [ WEDNESDAY ], length: "90", promo_code: "HALF50")
      assert_equal "This lesson is S$0 (S$40 off with FREE100). #{with_credit(60)} #{FREE}",
                   line(times: [ WEDNESDAY ], length: "90", promo_code: "FREE100"), "the credit it takes is said when the card pays nothing"
      assert_equal "#{with_credit(60)} #{held(500)}", line(times: [ SUNDAY ], place_ticket: "x", place_charge_cents: 500), "a distance charge is always the card's"
      assert_equal "#{with_credit(60)} #{held(4000)}", line(times: [ WEDNESDAY ], length: "90"), "credit covers 1 h of 1 h 30 min"
      assert_equal "#{with_credit(60)} S$40 is paid by card. #{FREE}", line(times: [ NEXT_WEDNESDAY ], length: "90"), "held later, 6 days before"
      assert_equal "#{with_credit(60)} #{held(8000)}", line(times: [ WEDNESDAY, SUNDAY ])
      assert_equal "#{with_credit(60)} S$160 is paid by card: S$80 of it is held now, not taken. #{FREE}",
                   line(times: [ WEDNESDAY, SUNDAY, NEXT_WEDNESDAY ]), "one covered, one held now, one held later"

      at_sample_time { post "#{PAGE}/book", params: { times: [ WEDNESDAY, SUNDAY ] } }
      assert_equal [ [ t("2026-12-16 07:00"), 8000 ] ], CardPayment.where(payer: lisa).map { [ _1.lesson.starts_at, _1.amount_cents ] }
    end
  end

  test "the credit left with the coach shows under the rate, only to the one who has it" do
    at_sample_time do
      get PAGE
      assert_select ".web-book-coach", text: /of credit until/, count: 0
      sign_in_as_lisa
      get PAGE
      assert_select ".web-book-coach", text: /of credit until/, count: 0
      give_credit(lisa, 90, expires_on: Date.new(2027, 10, 1))
      get PAGE
      assert_select ".web-book-coach .web-book-coach-line", text: "1 h 30 min of credit until 1 Oct 2027"
    end
  end

  test "with all their credit on booked lessons, the page says so where it says the card pays, but not for a class" do
    coach.coach_sports.sole.update!(class_rates: { "2" => 6000 })
    on_booked = " Your 1 h of credit is on lessons you've booked."
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        give_credit(lisa, 60)
        lesson = create_confirmed(learner: :chloe, payer: lisa, starts_at: t("2026-12-28 10:00"), ends_at: t("2026-12-28 11:00"))
        Credits::Settle.new(lesson, now: Time.current).call
        get PAGE
        assert_select ".web-money-line, .web-hint, p", text: /is held on your card, not taken\..*#{on_booked}/
      end
      assert_equal held(8000) + on_booked, line(times: [ WEDNESDAY ])
      assert_equal held(8000), line(times: [ WEDNESDAY ], class_size: "2")
    end
  end

  test "a custom time and a group class say what they hold too" do
    coach.coach_sports.sole.update!(class_rates: { "2" => 6000 })
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      # Fri 18 Dec, 6:00 to 7:15 am, inside the 6 days.
      assert_equal held(10_000), line(day: "2026-12-18", starts: "06:00", minutes: "75")
      give_credit(lisa, 60)
      assert_equal held(8000), line(times: [ WEDNESDAY ], class_size: "2"), "credit doesn't pay for a class; the most a place costs is held"
    end
  end

  # Sat 12 Dec, 5:00 pm and 6:00 pm are less than 24 hours away, Sun 13 Dec 9:00 am isn't.
  test "a lesson past its free cancelling says it is paid for even if cancelled, before it is asked for" do
    tonight, later = %w[2026-12-12T17:00:00+08:00 2026-12-12T18:00:00+08:00]
    one = "This lesson is less than 24 hours away: once Daniel accepts, you pay for it even if you cancel."
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      assert_equal "S$80 is held on your card, not taken. #{one}", line(times: [ tonight ])
      assert_equal "S$160 is held on your card, not taken. These lessons are less than 24 hours away: once Daniel accepts, " \
                   "you pay for them even if you cancel.", line(times: [ tonight, later ])
      first = "The first lesson is less than 24 hours away: once Daniel accepts, you pay for it even if you cancel. Later ones are f#{FREE.delete_prefix('F')}"
      assert_equal "S$160 is held on your card, not taken. #{first}", line(times: [ tonight, SUNDAY ])
      assert_equal "S$80 a lesson. #{first}", line(times: [ tonight ], repeat: "1")
      assert_equal "S$80 is held on your card, not taken. #{one}", line(day: "2026-12-12", starts: "17:15", minutes: "60")
      CoachSport.where(coach_profile: coach).update_all(class_rates: { "2" => 6000 })
      assert_equal "S$80 is held on your card, not taken. #{one.sub('lesson', 'class')}", line(times: [ tonight ], class_size: "2")

      # It is what cancelling the lesson then costs.
      at_sample_time do
        post "#{PAGE}/book", params: { times: [ tonight ] }
        lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
        lesson.update!(status: "confirmed")
        assert_equal "It's less than 24 hours before the lesson, so you pay S$80 and get no credit.",
                     Student::CancelPage.new(lesson, scope: nil, now: Time.current).intro_lines.first
      end

      give_credit(lisa, 60)
      assert_equal "Paid with your credit. #{one}", line(times: [ later ]), "credit used for it doesn't come back"
      assert_equal "#{with_credit(60)} S$80 is held on your card, not taken. #{first}", line(times: [ later, SUNDAY ]), "credit for the late one, the card for the next"
    end
  end

  test "a lesson that costs nothing is never said to be paid for" do
    PromoCode.create!(code: "ALLOFF", coach_profile: coach, percent_off: 100)
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      assert_match(/ #{FREE}\z/, line(times: [ "2026-12-12T17:00:00+08:00" ], promo_code: "ALLOFF"))
    end
  end

  test "the line says the coach's own cancellation window" do
    coach.update!(cancellation_night_before_minute: 20 * 60)
    at_sample_time { sign_in_as_lisa }
    assert_equal "Free to cancel until 8 pm the night before.", line(times: [ SUNDAY ])
    assert_equal "This lesson is past free cancelling, 8 pm the night before: once Daniel accepts, you pay for it even if you cancel.",
                 line(times: [ "2026-12-12T17:00:00+08:00" ])
  end

  test "only someone who can book here now gets the line" do
    at_sample_time { get MONEY, params: { times: [ SUNDAY ] } }
    assert_response :not_found
  end

  # Spec, "Promo codes": a custom time is sent from the same details, so its code is typed in the same row.
  test "a promo code with a custom time: the row is on the details, the line says what it takes off, and the lesson is booked with it" do
    code = PromoCode.create!(code: "SUMMER10", coach_profile: coach, percent_off: 50, weekly_weeks: 1)
    time = { day: "2026-12-18", starts: "06:00", minutes: "60" }
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
        get PAGE, params: time
      end
      assert_response :ok
      assert_select "input#book-promo[name=promo_code]"
      assert_equal "This lesson is S$40 (S$40 off with SUMMER10). #{held(4000)}", line(time.merge(promo_code: "summer10"))

      at_sample_time { post "#{PAGE}/book", params: time.merge(promo_code: "nope") }
      assert_equal "NOPE isn't a code we know. Check the spelling.", flash[:book_error]
      at_sample_time { post "#{PAGE}/book", params: time.merge(promo_code: "summer10") }
      lesson = Lesson.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_equal [ code, t("2026-12-18 06:00"), 4000 ], [ lesson.promo_code, lesson.starts_at, CardPayment.find_by!(lesson: lesson).amount_cents ]
    end
  end
end
