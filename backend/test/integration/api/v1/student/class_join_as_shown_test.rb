require "test_helper"

# The coach changes a weekly class's price or place while a student has its screen open: joining, waiting and changing the
# way of waiting do what the screen showed, or nothing. Sat 12 Dec 2026, 8:45 am. Daniel's Clinic is every Wednesday at
# 8:00 am from 16 Dec, S$60 each; a change with a notice of 14 days starts on Wed 30 Dec.
class StudentClassJoinAsShownTest < ActionDispatch::IntegrationTest
  NOBODY_JOINED = "Something about this class has changed, so no place is booked yet. Check it and press again.".freeze

  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def body = response.parsed_body
  def rates(cents) = (1..4).map { { students: _1, hourly_rate_cents: cents } }

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)
    @class = make_class
    give_card(lisa)
    lisa.update!(password: "correct-horse") if lisa.encrypted_password.blank?
    @headers = auth(:lisa)
  end

  def make_class(**more)
    GroupClasses::Create.new(coach, ActionController::Parameters.new({
      starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, repeats: true, location_name: "Kallang Tennis Centre",
      capacity: 4, title: "Clinic", rates: rates(6000)
    }.merge(more)), now: Time.current).call
  end

  def change(**params) = GroupClasses::ChangeTerms.new(@class, ActionController::Parameters.new(params), now: Time.current).call

  def screen(headers: @headers)
    get "/api/v1/student/group_classes/#{@class.shared_code}", headers: headers
    assert_response :ok
    body
  end

  # Presses as the app does, with what the screen came with.
  def press(step, headers: @headers, **more)
    post step["api_path"], params: { myself: true, child_names: [], child_birth_years: [], shown: step["shown"],
                                     one_week_class: step["one_week_class"] }.merge(more), headers: headers, as: :json
  end

  # Marcus and Priya fill a class of 2, so Lisa can only wait.
  def full_class
    @class = make_class(starts_at: "2026-12-17T08:00:00+08:00", capacity: 2, rates: rates(6000).first(2))
    %i[marcus priya].each { GroupClasses::Join.new(@class, users(_1), now: Time.current, myself: true).call }
  end

  def assert_changed(message)
    assert_response :conflict
    assert_equal [ "shown_changed", message ], body["error"].values_at("code", "message")
  end

  def mine = GroupClassPlace.where(payer: lisa)
  def waits = GroupClassWait.where(payer: lisa)

  { "a higher price from a later week" => { rates: 9000 },
    "a lower price at once" => { rates: 5000 },
    "another place from a later week" => { location_name: "Bishan Sports Hall" } }.each do |what, change|
    test "#{what}: nobody joins and nothing is held, and one more press joins as it reads then" do
      with_payments do
        old = screen["join"]
        change(**change, **(change[:rates] ? { rates: rates(change[:rates]) } : {}))
        assert_no_difference([ "GroupClassPlace.count", "GroupClassMember.count", "CardPayment.count", "Learner.count", "Notification.count" ]) do
          press(old, child_names: [ "Ethan" ], child_birth_years: [ 2016 ])
        end
        assert_changed(NOBODY_JOINED)

        press(screen["join"])
        assert_response :ok
        assert_equal "joined", body.dig("group_class", "state")
        assert_equal [ change[:rates] == 5000 ? 5000 : 6000 ], CardPayment.where(payer: lisa).map(&:amount_cents)
      end
    end
  end

  test "a planned change called off, and one put off to another day, are changes too" do
    change(rates: rates(9000))
    old = screen["join"]
    change(rates: rates(9000), starts_on: "2027-01-06")
    press(old)
    assert_changed(NOBODY_JOINED)
    old = screen["join"]
    change(rates: rates(6000))
    press(old)
    assert_changed(NOBODY_JOINED)
  end

  test "once the week shown has started, nobody joins the week after unseen" do
    old = screen["join"]
    travel_to t("2026-12-16 08:05")
    press(old)
    assert_changed(NOBODY_JOINED)
    assert_empty mine
  end

  test "the next class is late to cancel by now, which the page didn't say: nobody joins until it did" do
    closes_at = @class.cancellation_window_closes_at
    travel_to closes_at - 5.minutes
    old = screen["join"]
    travel_to closes_at + 5.minutes
    press(old)
    assert_changed(NOBODY_JOINED)
    assert_empty mine

    press(screen["join"])
    assert_response :ok
  end

  test "late to cancel by now is no news on the waiting list, which doesn't say it: the first press goes through" do
    full_class
    travel_to @class.cancellation_window_closes_at - 5.minutes
    old = screen["wait"]
    travel_to @class.cancellation_window_closes_at + 5.minutes
    press(old, way: "tell")
    assert_response :ok
    assert_equal [ "tell" ], waits.map(&:way)
  end

  test "the next class is cancelled: nobody joins from the week after unseen" do
    old = screen["join"]
    GroupClasses::ExtendWeekly.new(@class.group_class_series, now: Time.current).call
    GroupClasses::Close.call([ @class ], reason: "coach", now: Time.current)
    press(old)
    assert_changed(NOBODY_JOINED)
    assert_empty mine

    now = screen["join"]
    press(now)
    assert_response :ok
    assert_equal t("2026-12-23 08:00"), mine.joins(:group_class).minimum("group_classes.starts_at")
  end

  test "nothing the coach did: the screen reads the same whoever joins, and as a planned change starts" do
    change(rates: rates(9000), location_name: "Bishan Sports Hall")
    old = screen["join"]
    GroupClasses::Join.new(@class, users(:marcus), now: Time.current, myself: true).call
    travel_to t("2026-12-13 09:00")
    assert_equal old["shown"], screen["join"]["shown"]

    # On the day it starts the weekly class takes the planned price and place for its own.
    travel_to t("2026-12-30 06:00")
    old = screen["join"]
    GroupClasses::ExtendWeekly.new(@class.group_class_series, now: Time.current).call
    assert_nil @class.group_class_series.reload.next_on
    press(old)
    assert_response :ok
  end

  test "a court isn't on the screen of someone with no place, so another one stops nobody" do
    old = screen["join"]
    change(location_name: "Kallang Tennis Centre", location_detail: "Court 5")
    assert_no_match(/Court 5/, screen.to_json)
    press(old)
    assert_response :ok
  end

  test "sent again after a lost answer, it reads as the first time although the price changed in between" do
    old = screen["join"]
    press(old)
    assert_response :ok
    change(rates: rates(9000))
    assert_no_difference([ "GroupClassPlace.count", "Notification.count" ]) { press(old) }
    assert_response :ok
    assert_equal "joined", body.dig("group_class", "state")
  end

  test "sent again while the bank's approval waits, it names the same approval; and approving joins, whatever changed since" do
    with_payments do |fake|
      fake.needs_action = true
      old = screen["join"]
      press(old)
      first = body["error"]
      assert_equal "card_needs_approval", first["code"]
      change(rates: rates(9000))
      press(old)
      assert_equal first, body["error"]

      # Someone else added on the old screen is a new press.
      press(old, child_names: [ "Ethan" ], child_birth_years: [ 2016 ])
      assert_changed(NOBODY_JOINED)

      at = "/api/v1/student/payments/class_places/#{mine.paying.sole.id}"
      post "#{at}/setup", headers: @headers
      intent = body.dig("session", "intent_id")
      fake.approve(intent)
      post at, params: { intent_id: intent }, headers: @headers, as: :json
      assert_response :ok
      assert @class.places.confirmed.exists?(payer: lisa)
      assert_equal [ 6000 ], fake.held.map(&:last)
    end
  end

  test "an app that doesn't send what it showed joins, waits and changes its way as before" do
    old = screen["join"]
    change(rates: rates(5000))
    press(old.except("shown"))
    assert_response :ok

    full_class
    old = screen["wait"]
    change(rates: rates(5000).first(2))
    press(old.except("shown"), way: "tell")
    assert_response :ok
    way = body.dig("group_class", "waits", 0, "other_way")
    change(rates: rates(4000).first(2))
    post way["api_path"], params: { learner_id: waits.sole.learner_id, way: "automatic" }, headers: @headers, as: :json
    assert_response :ok
  end

  GroupClassWait::WAYS.each do |way|
    test "waiting, #{way}: nobody is put in line for another price, one more press is enough, and sent again it reads the same" do
      full_class
      old = screen["wait"]
      change(rates: rates(5000).first(2))
      press(old, way: way)
      assert_changed("Something about this class has changed, so nobody is added to the waiting list yet. Check it and press again.")
      assert_empty waits

      now = screen["wait"]
      press(now, way: way)
      assert_response :ok
      change(rates: rates(4000).first(2))
      press(now, way: way)
      assert_response :ok
      assert_equal [ way ], waits.map(&:way)
    end
  end

  # Lisa put Chloe in line to be told; Tom, her other parent, reads the class and would pay for the place.
  test "a child's other parent doesn't take on another price by changing to 'Join automatically'" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: %w[parent], password: "correct-horse")
    [ lisa, tom ].each { GuardianLink.find_or_create_by!(parent: _1, learner: learners(:chloe)) }
    full_class
    press(screen["wait"], way: "tell", myself: false, child_names: [ "Chloe" ])
    assert_response :ok
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    headers = bearer(body.fetch("token"))
    give_card(tom)
    send_way = lambda do |to|
      post to["api_path"], params: { learner_id: learners(:chloe).id, way: to["way"], shown: to["shown"] }, headers: headers, as: :json
    end

    old = screen(headers: headers).dig("waits", 0, "other_way")
    change(rates: rates(5000).first(2))
    send_way.(old)
    assert_changed("Something about this class has changed, so your choice for the waiting list isn't changed yet. Check it and press again.")
    assert_equal [ "tell", lisa ], GroupClassWait.sole.then { [ _1.way, _1.payer ] }

    now = screen(headers: headers).dig("waits", 0, "other_way")
    send_way.(now)
    assert_response :ok
    assert_equal [ "automatic", tom ], GroupClassWait.sole.then { [ _1.way, _1.payer ] }

    # Sent again after another change; and being told only costs nothing, so an old screen may ask for it.
    change(rates: rates(4000).first(2))
    send_way.(now)
    assert_response :ok
    send_way.(now.merge("way" => "tell"))
    assert_response :ok
    assert_equal "tell", GroupClassWait.sole.way
  end
end
