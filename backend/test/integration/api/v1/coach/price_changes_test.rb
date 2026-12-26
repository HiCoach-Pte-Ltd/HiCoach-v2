require "test_helper"

# New rates and price rises (slice 6): the price sheet, a rise reaching the recurring classes the
# coach picks 14 days or more after their students are told, a drop reaching them at once, one-off
# lessons keeping their price, and replacing or calling off a planned rise. Daniel teaches tennis at
# S$80 an hour; his running series are Ravi's Mondays, Sarah Chen's Thursdays and Chloe's Saturdays.
class CoachPriceChangesApiTest < ActionDispatch::IntegrationTest
  def body = response.parsed_body
  def error_code = body.dig("error", "code")
  def error_message = body.dig("error", "message")
  def at_sample_time(&) = travel_to(t("2026-12-12 08:45"), &)

  setup do
    @tennis = CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
  end

  def change_rate(cents, **params)
    patch "/api/v1/coach/sports/#{@tennis.id}", params: { hourly_rate_cents: cents, **params }, headers: auth(:daniel), as: :json
  end

  def rates(*fixtures) = fixtures.map { lessons(_1).reload.rate_cents }

  # The payers of Daniel's one-off lessons still to come at the sample time, booked or asked for.
  def one_off_payers
    Lesson.where(coach_profile: coach_profiles(:daniel), recurring_series_id: nil, status: %w[waiting_for_coach confirmed])
          .where("starts_at > ?", t("2026-12-12 08:45")).filter_map(&:payer).uniq
  end

  test "the price sheet shows each recurring class, the earliest start and the lessons that keep their price" do
    at_sample_time do
      get "/api/v1/coach/sports/#{@tennis.id}/price_change", params: { hourly_rate_cents: 9000 }, headers: auth(:daniel)
    end
    assert_response :ok
    assert_matches_example "coach_price_change.json", body
    assert_equal [ "S$90 an hour", "S$80 an hour", "2026-12-27", "2026-12-27" ],
                 body.values_at("rate_label", "previous_rate_label", "earliest_rise_on", "rises_from_on")
    assert_equal [ [ "Ravi", "Mondays at 7:00 pm", "rise" ], [ "Sarah", "Thursdays at 6:00 pm", "rise" ], [ "Chloe", "Saturdays at 11:00 am", "rise" ] ],
                 body["series"].map { _1.values_at("student", "when", "change") }
    assert_equal "Goes up to S$90 an hour from Sun 27 Dec.", body["series"].first["line"]
    assert_equal "Students in a weekly lesson you pick are told today. A rise reaches their lessons from Sun 27 Dec, and they can cancel the weekly lesson free. " \
                 "Only a lesson already inside your cancellation window is still charged.",
                 body["lines"].first
    assert_equal "Lesson links already sent keep their price.", body["lines"].last
    count = Lesson.where(coach_profile: coach_profiles(:daniel), recurring_series_id: nil, status: %w[waiting_for_coach confirmed])
                  .where("starts_at > ?", t("2026-12-12 08:45")).count
    assert_includes body["lines"], "#{count} one-off lessons booked or asked for keep their price. Their students are told the new rate is for new bookings."

    at_sample_time do
      get "/api/v1/coach/sports/#{@tennis.id}/price_change", params: { hourly_rate_cents: 7000, starts_on: "2027-01-04" }, headers: auth(:daniel)
    end
    assert_equal [ "drop" ] * 3, body["series"].map { _1["change"] }
    assert_equal "Goes down to S$70 an hour from the next lesson.", body["series"].first["line"]
    assert_equal "2027-01-04", body["rises_from_on"]
  end

  test "the price sheet says a package priced as a discount follows, and it then does" do
    package = Package.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hours: 10, price_cents: 72_000, discount_percent: 10)
    line = "Your package priced as a discount off your rate follows it."
    shown = [ 8000, 9000 ].map do |cents|
      at_sample_time { get "/api/v1/coach/sports/#{@tennis.id}/price_change", params: { hourly_rate_cents: cents }, headers: auth(:daniel) }
      body["lines"].include?(line)
    end
    assert_equal [ false, true ], shown, "said only when the rate changes"
    assert_equal 72_000, package.reload.price_cents

    at_sample_time { change_rate(9000) }
    assert_includes body["lines"], line
    assert_equal 81_000, package.reload.price_cents
  end

  test "a rise for every recurring class reaches lessons from 14 days after the students are told" do
    at_sample_time { change_rate(9000, applies_to: "all_series") }
    assert_response :ok
    assert_matches_example "coach_sport_rate.json", body
    assert_equal 9000, body["sports"].sole["hourly_rate_cents"]
    assert_equal [ "Tennis is now S$90 an hour for new bookings.",
                   "3 weekly lessons go up to S$90 an hour from Sun 27 Dec. Their students have been told." ], body["lines"].first(2)

    # Lessons before Sun 27 Dec keep S$80; the ones from then take S$90. One-off lessons keep their price.
    assert_equal [ 8000, 8000, 9000 ], rates(:ravi_nair_dec_14, :ravi_nair_dec_21, :ravi_nair_dec_28)
    assert_equal [ 8000, 9000 ], rates(:sarah_chen_dec_17, :sarah_chen_dec_31)
    assert_equal [ 8000, 8000, 9000 ], rates(:chloe_today, :chloe_dec_19, :chloe_jan_2)
    assert_equal 8000, lessons(:alex_next_sunday).reload.rate_cents
    ravi = recurring_series(:ravi_mondays).reload
    assert_equal [ 8000, 9000, t("2026-12-27 00:00") ], [ ravi.rate_cents, ravi.next_rate_cents, ravi.next_rate_from ]

    told = Notification.where(kind: "price_rise").map { [ _1.user, _1.data.values_at("rate_cents", "previous_rate_cents", "starts_on") ] }
    assert_equal [ users(:lisa), users(:ravi_nair), users(:sarah_chen) ].sort_by(&:id), told.map(&:first).sort_by(&:id)
    assert_equal [ [ 9000, 8000, "2026-12-27" ] ], told.map(&:last).uniq
    rise_for_new = Notification.where(kind: "rate_rise_for_new_bookings")
    assert_equal one_off_payers.sort_by(&:id), rise_for_new.map(&:user).sort_by(&:id)
    assert rise_for_new.any?
    alex = rise_for_new.find_by!(user: users(:alex))
    assert_includes alex.data["lessons"], { "lesson_id" => lessons(:alex_next_sunday).id, "starts_at" => lessons(:alex_next_sunday).starts_at.iso8601, "rate_cents" => 8000 }

    # Lessons made later from the series take the rise; once it has started it is the series' rate.
    travel_to(t("2026-12-20 03:17")) { Series::Extend.new(recurring_series(:ravi_mondays), now: Time.current).call }
    assert_equal 9000, Lesson.find_by!(recurring_series: ravi, starts_at: t("2027-01-04 19:00")).rate_cents
    assert_equal 8000, ravi.reload.rate_cents
    travel_to(t("2026-12-27 03:17")) { Series::Extend.new(ravi, now: Time.current).call }
    assert_equal [ 9000, nil, nil, nil ], ravi.reload.values_at(:rate_cents, :next_rate_cents, :next_rate_from, :price_change_id)
  end

  def price_list(cents)
    get "/api/v1/coach/sports/#{@tennis.id}/price_change", params: { hourly_rate_cents: cents }, headers: auth(:daniel)
    body["shown"]
  end

  test "a weekly lesson that began after the list was shown keeps its price and is named, also when it is sent again" do
    late = recurring_series(:chloe_saturdays)
    at_sample_time do
      late.update_columns(status: "waiting_for_coach")
      shown = price_list(9000)
      late.update_columns(status: "active")
      2.times { change_rate(9000, applies_to: "all_series", shown: shown) }
    end
    assert_response :ok
    assert_includes body["lines"], "Chloe's weekly lesson, Saturdays at 11:00 am, wasn't on the list you saw, so it keeps S$80 an hour. " \
                                   "To change it too, set the rate again and pick it."
    assert_nil late.reload.next_rate_cents
    assert_equal 9000, recurring_series(:ravi_mondays).reload.next_rate_cents
    assert_equal 2, Notification.where(kind: "price_rise").count

    at_sample_time { change_rate(9000, applies_to: "all_series", shown: price_list(9000)) }
    assert_equal 9000, late.reload.next_rate_cents
  end

  test "a new rate that would do something else than the list said changes nothing, and one more press does what it says now" do
    ravi = recurring_series(:ravi_mondays)
    at_sample_time do
      shown = price_list(9000)
      # Another phone put his weekly lesson up meanwhile: the rise the list told of would be a drop at once.
      ravi.update_columns(rate_cents: 10_000)
      change_rate(9000, applies_to: "some_series", series_ids: [ ravi.id ], shown: shown)
      assert_equal [ 409, "shown_changed", "What the new rate does to your weekly lessons has changed, so nothing is changed yet. Check it and press again." ],
                   [ response.status, error_code, error_message ]
      assert_equal [ 10_000, 8000 ], [ ravi.reload.rate_cents, @tennis.reload.hourly_rate_cents ]

      now = price_list(9000)
      2.times { change_rate(9000, applies_to: "some_series", series_ids: [ ravi.id ], shown: now) }
      assert_response :ok
      assert_equal [ 9000, 9000 ], [ ravi.reload.rate_cents, @tennis.reload.hourly_rate_cents ]
      assert_equal 1, Notification.where(kind: "price_drop").count
    end
  end

  test "the list reads a rise that has started as the rate now, before the nightly job" do
    ravi = recurring_series(:ravi_mondays)
    ravi.update_columns(next_rate_cents: 9000, next_rate_from: t("2026-12-12 00:00"))
    at_sample_time { price_list(9000) }
    assert_equal [ "S$90 an hour", "same", nil ], body["series"].find { _1["id"] == ravi.id }.values_at("rate_label", "change", "planned_line")
    assert_equal 8000, ravi.reload.rate_cents
  end

  test "a rise for some recurring classes from a later date the coach picks" do
    at_sample_time do
      change_rate(9000, applies_to: "some_series", series_ids: [ recurring_series(:ravi_mondays).id ], starts_on: "2027-01-01")
    end
    assert_response :ok
    assert_equal "1 weekly lesson goes up to S$90 an hour from Fri 1 Jan. Their students have been told.", body["lines"].second
    assert_equal [ 8000, 8000, 8000 ], rates(:ravi_nair_dec_14, :ravi_nair_dec_21, :ravi_nair_dec_28)
    assert_equal [ 8000, 8000 ], rates(:sarah_chen_dec_17, :sarah_chen_dec_31)
    assert_equal t("2027-01-01 00:00"), recurring_series(:ravi_mondays).reload.next_rate_from
    assert_nil recurring_series(:chloe_saturdays).reload.next_rate_from
    assert_equal [ users(:ravi_nair) ], Notification.where(kind: "price_rise").map(&:user)
  end

  test "a recurring class kept at the old price is brought up later, with the rate as it is by then" do
    at_sample_time do
      change_rate(9000)
      assert_empty Notification.where(kind: "price_rise")
      change_rate(9000, applies_to: "some_series", series_ids: [ recurring_series(:ravi_mondays).id ])
    end
    assert_response :ok
    assert_equal "1 weekly lesson goes up to S$90 an hour from Sun 27 Dec. Their students have been told.", body["lines"].second
    assert_equal [ 9000, t("2026-12-27 00:00") ], recurring_series(:ravi_mondays).reload.values_at(:next_rate_cents, :next_rate_from)
    assert_equal [ users(:ravi_nair) ], Notification.where(kind: "price_rise").map(&:user)
  end

  test "a new rate refuses a start too soon, a class that isn't the coach's and an unknown way to apply it" do
    at_sample_time do
      [ "2026-12-26", "9" * 200 ].each do |day|
        change_rate(9000, applies_to: "all_series", starts_on: day)
        assert_response :unprocessable_entity
        assert_equal [ "rise_date", "Pick a start from Sun 27 Dec, at least 14 days after your students are told." ], [ error_code, error_message ]
      end

      change_rate(9000, applies_to: "some_series", series_ids: [ recurring_series(:sarah_koh_wednesdays).id ])
      assert_equal [ 422, "price_series" ], [ response.status, error_code ]
      change_rate(9000, applies_to: "some_series")
      assert_equal "price_series", error_code
      change_rate(9000, applies_to: "everyone")
      assert_equal "price_applies_to", error_code
      change_rate(50)
      assert_equal "invalid_rate", error_code
    end
    assert_equal 8000, @tennis.reload.hourly_rate_cents
    assert_equal 0, PriceChange.count
    assert_equal 0, Notification.where(kind: %w[price_rise rate_rise_for_new_bookings]).count
  end

  test "a drop reaches the picked classes' lessons not yet held at once, and booked one-off lessons keep their price" do
    at_sample_time { change_rate(7000, applies_to: "all_series") }
    assert_response :ok
    assert_equal [ "Tennis is now S$70 an hour for new bookings.",
                   "3 weekly lessons go down to S$70 an hour from the next lesson. Their students have been told." ], body["lines"].first(2)
    assert_equal [ 7000, 7000, 7000 ], rates(:chloe_today, :ravi_nair_dec_14, :sarah_chen_dec_31)
    assert_equal 7000, recurring_series(:ravi_mondays).reload.rate_cents
    assert_equal 8000, lessons(:alex_next_sunday).reload.rate_cents
    assert_equal 3, Notification.where(kind: "price_drop").count
    assert_equal 0, Notification.where(kind: "rate_rise_for_new_bookings").count
  end

  test "a drop reaches only lessons still to come, and never raises one that costs less already" do
    lessons(:ravi_nair_dec_28).update!(rate_cents: 6000)
    travel_to(t("2026-12-12 11:30")) { change_rate(7000, applies_to: "all_series") }   # Chloe's lesson has started
    assert_response :ok
    assert_equal [ 8000, 7000, 6000 ], rates(:chloe_today, :chloe_dec_19, :ravi_nair_dec_28)
  end

  test "calling a rise off leaves a lesson at the price it was given another way" do
    at_sample_time { change_rate(9000, applies_to: "all_series") }
    lessons(:ravi_nair_dec_28).update!(rate_cents: 6000)
    at_sample_time { change_rate(8000, applies_to: "all_series") }
    assert_equal [ 8000, 6000 ], rates(:chloe_jan_2, :ravi_nair_dec_28)
  end

  test "a weekly lesson that has ended keeps its price, and its student isn't told" do
    recurring_series(:chloe_saturdays).update!(status: "ended")
    at_sample_time { change_rate(7000, applies_to: "all_series") }
    assert_includes body["lines"], "2 weekly lessons go down to S$70 an hour from the next lesson. Their students have been told."
    assert_equal [ 8000, 8000, 7000 ], rates(:chloe_today, :chloe_jan_2, :ravi_nair_dec_14)
    assert_not Notification.exists?(user: users(:lisa), kind: "price_drop")
  end

  test "a new rate for new bookings only leaves every recurring class as it is" do
    at_sample_time { change_rate(9000) }
    assert_response :ok
    assert_equal "Tennis is now S$90 an hour for new bookings.", body["lines"].first
    assert_equal [ 8000, 8000 ], rates(:ravi_nair_dec_28, :chloe_jan_2)
    assert_nil recurring_series(:ravi_mondays).reload.next_rate_from
    assert_equal 0, Notification.where(kind: "price_rise").count
    assert_equal one_off_payers.size, Notification.where(kind: "rate_rise_for_new_bookings").count
    assert_equal "new_bookings", PriceChange.sole.applies_to
    assert_nil PriceChange.sole.rises_from

    at_sample_time { get "/api/v1/coach/price_changes", headers: auth(:daniel) }
    assert_equal [], body["price_changes"]
  end

  test "a planned rise is listed, and calling it off puts every class back and tells its students" do
    at_sample_time { change_rate(9000, applies_to: "all_series") }
    at_sample_time { get "/api/v1/coach/price_changes", headers: auth(:daniel) }
    assert_response :ok
    assert_matches_example "coach_price_changes.json", body
    planned = body["price_changes"].sole
    assert_equal [ "Tennis", "2026-12-27", "A rise to S$90 an hour starts on Sun 27 Dec." ], planned.values_at("sport", "starts_on", "line")
    assert_equal [ "Ravi", "Sarah", "Chloe" ], planned["series"].map { _1["student"] }

    at_sample_time { delete "/api/v1/coach/price_changes/#{planned['id']}", headers: auth(:daniel) }
    assert_response :ok
    assert_equal [], body["price_changes"]
    assert_equal [ 8000, 8000, 8000 ], rates(:ravi_nair_dec_28, :sarah_chen_dec_31, :chloe_jan_2)
    assert_nil recurring_series(:chloe_saturdays).reload.next_rate_from
    assert_equal [ [ 8000, 9000 ] ], Notification.where(kind: "price_rise_cancelled").map { _1.data.values_at("rate_cents", "cancelled_rate_cents") }.uniq
    assert_equal 3, Notification.where(kind: "price_rise_cancelled").count
    assert_equal 9000, @tennis.reload.hourly_rate_cents

    at_sample_time { assert_same_when_sent_again }
    delete "/api/v1/coach/price_changes/#{planned['id']}", headers: auth(:new_coach)
    assert_response :not_found
  end

  test "a rise that has started can't be called off" do
    at_sample_time { change_rate(9000, applies_to: "all_series") }
    rise = PriceChange.sole
    travel_to(t("2026-12-27 00:05")) { delete "/api/v1/coach/price_changes/#{rise.id}", headers: auth(:daniel) }
    assert_equal [ 409, "not_planned" ], [ response.status, error_code ]
    assert_nil rise.reload.cancelled_at
  end

  test "a new change for a class replaces its planned rise" do
    at_sample_time { change_rate(9000, applies_to: "all_series") }
    at_sample_time do
      change_rate(9500, applies_to: "some_series", series_ids: [ recurring_series(:ravi_mondays).id ], starts_on: "2027-01-04")
    end
    assert_response :ok
    ravi = recurring_series(:ravi_mondays).reload
    assert_equal [ 8000, 9500, t("2027-01-04 00:00") ], [ ravi.rate_cents, ravi.next_rate_cents, ravi.next_rate_from ]
    assert_equal 8000, lessons(:ravi_nair_dec_28).reload.rate_cents
    assert_equal 9000, lessons(:chloe_jan_2).reload.rate_cents

    # Back to S$80 for every class: no class rises any more, and each student is told.
    at_sample_time { change_rate(8000, applies_to: "all_series") }
    assert_response :ok
    assert_equal [ 8000, 8000 ], rates(:chloe_jan_2, :sarah_chen_dec_31)
    assert_equal 3, Notification.where(kind: "price_rise_cancelled").count
    at_sample_time { get "/api/v1/coach/price_changes", headers: auth(:daniel) }
    assert_equal [], body["price_changes"]
  end

  test "a sport's first rate reaches nothing else" do
    post "/api/v1/coach/sports", params: { sport_id: sports(:tennis).id }, headers: auth(:new_coach), as: :json
    id = body["sports"].sole["id"]
    patch "/api/v1/coach/sports/#{id}", params: { hourly_rate_cents: 9000 }, headers: auth(:new_coach), as: :json
    assert_response :ok
    assert_equal [ "Tennis is now S$90 an hour for new bookings." ], body["lines"]
    assert_equal 0, PriceChange.count

    get "/api/v1/coach/sports/#{@tennis.id}/price_change", params: { hourly_rate_cents: 9000 }, headers: auth(:new_coach)
    assert_response :not_found
  end
end
