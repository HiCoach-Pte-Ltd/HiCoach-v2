require "test_helper"

# The booking page's details step (spec, "Simpler booking screens", 11 Dec 2026): "Place", "Court
# booking" and "Note" as three rows that show what is set and open when tapped, and one line about the
# money above "Ask Daniel", which the page asks GET /daniel-reyes/money for as starts are picked. The
# card part shows only when the price is held at booking: a lesson in the next 6 days that credit
# doesn't cover. Sat 12 Dec 2026, 8:45 am: Daniel teaches tennis at S$80 an hour; Lisa pays for Chloe.
class WebBookingDetailsTest < ActionDispatch::IntegrationTest
  PAGE = "/daniel-reyes".freeze
  MONEY = "#{PAGE}/money".freeze
  FREE = "Free to cancel until 24 hours before.".freeze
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
    css_select("[data-book-money-line]").sole.text
  end

  def held(cents) = "#{Copy.money(cents)} is held on your card, not taken. #{FREE}"

  test "the details are three rows that say what is set, with the fields they always had" do
    at_sample_time do
      sign_in_as_lisa
      get PAGE
    end
    rows = css_select("details.web-pick summary").map { |summary| summary.css("span").map(&:text) }
    assert_equal [ [ "Place", "Agree with Daniel" ], [ "Court booking", "Not sure yet" ], [ "Note", "Add" ] ], rows
    assert_equal "Needed for a class", css_select('[data-book-row="place"]').sole["data-needed"]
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

  test "while payments are off nothing is held, so the line is only the cancelling" do
    at_sample_time { sign_in_as_lisa }
    assert_equal FREE, line(times: [ SUNDAY ])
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
      assert_equal FREE, line(times: [ NEXT_WEDNESDAY ]), "after the 6 days nothing is held at booking"
      assert_equal held(16_000), line(times: [ SUNDAY, WEDNESDAY, NEXT_WEDNESDAY ]), "only the lessons held now, added up"
      assert_equal FREE, line(times: [ SUNDAY ], repeat: "1"), "a weekly request is held once Daniel accepts"
      assert_equal held(9500), line(times: [ SUNDAY ], place_ticket: "picked", place_charge_cents: "1500"), "with the distance charge shown"

      at_sample_time { post "#{PAGE}/book", params: { times: [ SUNDAY, WEDNESDAY, NEXT_WEDNESDAY ] } }
      assert_equal 16_000, CardPayment.where(payer: lisa).sum(:amount_cents)
    end
  end

  test "credit pays first, the earliest lesson first, as booking takes it" do
    with_payments do
      at_sample_time do
        sign_in_as_lisa
        give_card(lisa)
      end
      give_credit(lisa, 60)
      assert_equal FREE, line(times: [ SUNDAY ]), "credit covers it"
      assert_equal held(4000), line(times: [ WEDNESDAY ], length: "90"), "credit covers 1 h of 1 h 30 min"
      assert_equal held(8000), line(times: [ WEDNESDAY, SUNDAY ])

      at_sample_time { post "#{PAGE}/book", params: { times: [ WEDNESDAY, SUNDAY ] } }
      assert_equal [ [ t("2026-12-16 07:00"), 8000 ] ], CardPayment.where(payer: lisa).map { [ _1.lesson.starts_at, _1.amount_cents ] }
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

  test "the line says the coach's own cancellation window" do
    coach.update!(cancellation_night_before_minute: 20 * 60)
    at_sample_time { sign_in_as_lisa }
    assert_equal "Free to cancel until 8 pm the night before.", line(times: [ SUNDAY ])
  end

  test "only someone who can book here now gets the line" do
    at_sample_time { get MONEY, params: { times: [ SUNDAY ] } }
    assert_response :not_found
  end
end
