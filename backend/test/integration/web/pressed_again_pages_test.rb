require "test_helper"

# A form on hicoach.app whose answer was lost, pressed again (Student::SentAgain): it shows what the first press did, and
# nothing is written, told, held or charged twice. Lisa pays for Chloe's lessons with Daniel; it is Sat 12 Dec 2026.
class WebPressedAgainPagesTest < ActionDispatch::IntegrationTest
  def coach = coach_profiles(:daniel)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)
  def today = lessons(:chloe_today)
  def page = "/home/lessons/#{today.id}"
  def words = css_select("main").text.squish

  def as_lisa(at = "2026-12-12 08:45")
    travel_to(t(at)) do
      post "/auth/password", params: { email: lisa.email, password: "correct-horse", return_to: "/home" }
      yield
    end
  end

  def rates = CoachSport.create!(coach_profile: coach, sport: sports(:tennis), hourly_rate_cents: 8000)

  # Its page, "/g/2GYA8".
  def make_class(starts_at, capacity:)
    rates
    asked = { starts_at: starts_at, duration_minutes: 60, location_name: "Kallang", capacity: capacity, min_students: 1, title: "Clinic",
              rates: (1..capacity).map { { students: _1, hourly_rate_cents: 4000 } } }
    at = t("2026-12-11 08:45")
    travel_to(at) { GroupClasses::Create.new(coach, ActionController::Parameters.new(asked), now: at).call }
  end

  # The press, twice, says this; answers what the page reads.
  def assert_says(said, except: "", &press)
    assert_includes assert_same_page_when_pressed_again(except: except, &press).last, said
  end

  # A refusal of something else than what was done.
  def assert_refuses(said)
    follow_redirect! while response.redirect?
    assert_includes words, said
  end

  test "Daniel's request to move: the same time says it moved, another time is refused" do
    as_lisa do
      request = Reschedules::Propose.new(coach, today, times: [ t("2026-12-13 09:00"), t("2026-12-16 07:00") ], now: Time.current).call
      assert_says("The lesson is now Sun 13 Dec, 9:00 am. Daniel has been told.") do
        post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-13T09:00:00+08:00" }
      end
      post "#{page}/requests/#{request.id}/accept", params: { starts_at: "2026-12-16T07:00:00+08:00" }
      assert_refuses "That request isn't waiting for an answer any more."
    end
    assert_equal t("2026-12-13 09:00"), today.reload.starts_at
  end

  test "a weekly request taken back" do
    rates
    as_lisa do
      post "/daniel-reyes/book", params: { times: [ "2026-12-16T07:00:00+08:00" ], repeat: "1", learner_id: chloe.id }
      series = RecurringSeries.find_by!(payer: lisa, status: "waiting_for_coach")
      assert_says("You took your request back. Nothing is charged.") { post "/home/requests/#{series.id}/take_back" }
    end
  end

  test "a report that Daniel didn't show up, and taking it back" do
    as_lisa("2026-12-12 11:12") do
      assert_says("Daniel has your report.") { post "#{page}/no-show" }
      assert_says("Your report is taken back. The lesson goes on as booked.") { post "#{page}/no-show/take_back" }
    end
  end

  test "weather: the same time is said again, another time is refused" do
    as_lisa("2026-12-12 11:25") do
      assert_says("Daniel has your weather report.") { post "#{page}/weather", params: { stopped_at: "2026-12-12T11:20:00+08:00" } }
      post "#{page}/weather", params: { stopped_at: "2026-12-12T11:15:00+08:00" }
      assert_refuses "Weather can be reported once for a lesson"
    end
  end

  test "words about a lesson, with a photo, and a PDF added later" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      photo, pdf = [ [ "IMG_1.jpg", "image/jpeg" ], [ "court.pdf", "application/pdf" ] ].map do |name, type|
        post "#{page}/disagree/files", params: { name: name, content_type: type, byte_size: 2_000 }, as: :json
        response.parsed_body.fetch("id").tap { MediaStore.current.put(DisagreementFile.find(_1).key, byte_size: 2_000, content_type: type) }
      end
      assert_says("Sent. Daniel is told") { post "#{page}/disagree", params: { text: "Daniel left at 11:30.", file_ids: [ photo ] } }
      assert_says("Added. Daniel is told.") { put "#{page}/disagree/files", params: { file_ids: [ pdf ] } }
      post "#{page}/disagree", params: { text: "Daniel left at 11:40." }
      assert_refuses Copy.refusal("cant_disagree")
    end
  ensure
    MediaStore.current = MediaStore::Fake.new
  end

  test "a holiday set, and removed" do
    as_lisa do
      assert_says("Your holiday, Sat 19 Dec – Sat 9 Jan, is set.", except: " Daniel has been told.") do
        post "/account/holidays", params: { starts_on: "2026-12-19", ends_on: "2027-01-09" }
      end
      path = "/account/holidays/#{StudentHoliday.sole.id}/remove"
      post path
      rows = every_row
      post path
      assert_refuses "That holiday isn't on your list any more."
      assert_response :ok
      assert_equal rows, every_row
    end
  end

  test "a holiday that had started, removed" do
    holiday = StudentHoliday.create!(learner: chloe, starts_on: Date.new(2026, 12, 10), ends_on: Date.new(2026, 12, 20), set_by: lisa)
    as_lisa do
      path = "/account/holidays/#{holiday.id}/remove"
      post path
      rows = every_row
      post path
      assert_refuses "That holiday isn't on your list any more."
      assert_equal rows, every_row
    end
  end

  test "a child added, and removed; a second parent removed" do
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(lisa, chloe, now: t("2026-12-12 08:00")), tom, now: t("2026-12-12 08:00"))
    as_lisa do
      assert_says("Ethan is added.") { post "/account/children", params: { name: "Ethan", birth_year: "2019" } }
      ethan = Learner.find_by!(name: "Ethan")
      2.times { post "/account/children/#{ethan.id}/remove" }
      assert_refuses "That child isn't on your list."
      assert_says("Tom Lee is no longer a parent of Chloe.") { post "/account/children/#{chloe.id}/parents/#{tom.id}/remove" }
    end
  end

  test "a place in a class cancelled, late too, is charged and told once" do
    group_class = make_class("2026-12-12T18:00:00+08:00", capacity: 4)
    give_card(lisa)
    with_payments do |fake|
      as_lisa do
        post "/g/#{group_class.display_code}/join", params: { child_names: [ "Chloe" ] }
        assert_says("The place is cancelled.", except: " already") do
          post "/g/#{group_class.display_code}/leave", params: { learner_id: chloe.id, scope: "this_class" }
        end
        assert_equal [ [ "cancelled", 4000 ] ], group_class.places.pluck(:status, :late_charge_cents)
        assert_equal [ 1, 0 ], [ CardPayment.where(group_class_place: group_class.places).count, fake.released.size ]
        # Somebody else's place still isn't theirs to cancel.
        post "/g/#{group_class.display_code}/leave", params: { learner_id: learners(:marcus).id, scope: "this_class" }
        assert_refuses "You don't have a place in this class."
      end
    end
  end

  test "a place in line: joining the list, being given a place from it, and giving it up" do
    group_class = make_class("2026-12-16T18:00:00+08:00", capacity: 2)
    place, = %i[marcus alex].map { group_class.places.create!(learner: learners(_1), payer: users(_1)) }
    path = "/g/#{group_class.display_code}"
    as_lisa do
      assert_says("You're on the waiting list") { post "#{path}/wait", params: { way: "tell", child_names: [ "Chloe" ] }.merge(myself: "1") }
      me = Learner.find_by!(user: lisa)
      assert_says(GroupClasses::WaitingList::LEFT_NOTICE) { post "#{path}/stop_waiting", params: { learner_id: me.id } }
      place.update!(status: "cancelled", cancelled_at: Time.current)
      assert_says("Chloe is in Clinic on Wed 16 Dec") { post "#{path}/wait_way", params: { learner_id: chloe.id, way: "automatic" } }
      assert_includes group_class.places.confirmed.pluck(:learner_id), chloe.id
    end
  end

  test "a first review" do
    lisa_rates = -> { post "/home/reviews/daniel-reyes", params: { stars: "5", words: "Patient with Chloe." } }
    today.update_columns(status: "completed")
    as_lisa("2026-12-12 12:30") { assert_says("Thanks. Your review of Daniel is saved.", &lisa_rates) }
  end

  test "a chat message is sent once; other words from the same page are another message" do
    as_lisa do
      get "/chat/daniel-reyes"
      press = css_select("#chat-write input[name=press]").sole["value"]
      assert_says("Is Sunday free?") { post "/chat/daniel-reyes/messages", params: { text: "Is Sunday free?", press: press } }
      post "/chat/daniel-reyes/messages", params: { text: "Or Monday?", press: press }
      assert_equal [ "Is Sunday free?", "Or Monday?" ], Message.order(:created_at, :body).pluck(:body)
      # A press that isn't one, as from a page opened before there was one.
      [ {}, { press: "x" } ].each { post "/chat/daniel-reyes/messages", params: { text: "Thanks", **_1 } }
      assert_equal 2, Message.where(body: "Thanks").count
    end
  end

  test "Apple Calendar turned off" do
    lisa.calendar_connections.destroy_all
    sign_in = AllowlistedJwt.create!(user: lisa, jti: SecureRandom.uuid, exp: t("2027-01-12 08:45"))
    CalendarConnection.create!(user: lisa, provider: "iphone", phone_id: SecureRandom.uuid, allowlisted_jwt: sign_in)
    as_lisa { assert_says("Apple Calendar turned off.") { post "/account/calendar/turn_off" } }
  end

  test "closing the account: pressed again, the page says that it is closed" do
    sarah = users(:sarah_koh).tap { _1.update!(password: "correct-horse") }
    travel_to(t("2026-12-12 08:45")) do
      post "/auth/password", params: { email: sarah.email, password: "correct-horse", return_to: "/home" }
      signed_in = cookies.to_hash.dup
      post "/account/close", params: { confirm: "CLOSE" }
      assert_redirected_to "/home"
      signed_in.each { |name, value| cookies[name] = value }
      post "/account/close", params: { confirm: "CLOSE" }
      follow_redirect!
      assert_select "[role=alert]", Identity::Access::CLOSED
    end
  end
end
