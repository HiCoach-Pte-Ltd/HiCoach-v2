require "test_helper"
require_relative "admin/admin_test_helper"

# An address that names two things, a request of a lesson or a file of a disagreement, finds the second only inside
# the first, also when the first is the person's own. The same for a chat, which its address names by the coach alone,
# and for what one coach wrote about a student another coach has too. Sat 12 Dec 2026, 8:45 am.
class FoundInsideItsOwnTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  setup { travel_to t("2026-12-12 08:45") }

  def now = Time.current
  def daniel = coach_profiles(:daniel)
  def mei = coach_profiles(:mei)
  def lisa = users(:lisa)
  def chloe = learners(:chloe)

  def browser_sign_in(user) = post("/auth/password", params: { email: user.email, password: "correct-horse", return_to: "/home" })

  def file(**about)
    disagreement = Disagreement.create!(**about, side: "student", opened_by: lisa, opened_at: now, reason: "It rained.")
    DisagreementFile.create!(**about, disagreement: disagreement, attached_at: now, uploaded_by: lisa, side: "student", key: "disagreements/#{SecureRandom.hex(4)}.pdf",
                                      name: "x.pdf", content_type: "application/pdf")
  end

  def group_class(at: "2026-12-16 08:00", coach: daniel)
    GroupClass.create!(coach_profile: coach, sport: sports(:tennis), title: "Juniors", starts_at: t(at), ends_at: t(at) + 1.hour, capacity: 4,
                       status: "open", location_name: "Kallang", rates: (1..4).to_h { [ _1.to_s, 5000 ] })
  end

  test "a request to move one lesson isn't found inside another" do
    alexs = reschedule_requests(:alex_moves_sunday)
    daniels = RescheduleRequest.create!(lesson: lessons(:marcus_today), requested_by: daniel.user, scope: "this_lesson", status: "waiting",
                                        new_starts_at: t("2026-12-20 11:00"), new_ends_at: t("2026-12-20 12:00"))
    lesson = lessons(:chloe_dec_19)
    headers = auth(:lisa)
    browser_sign_in(lisa)
    { "take_back" => alexs, "accept" => daniels, "decline" => daniels }.each do |answer, request|
      post "/api/v1/student/lessons/#{lesson.id}/requests/#{request.id}/#{answer}", headers: headers, as: :json
      assert_response :not_found, answer
      post "/home/lessons/#{lesson.id}/requests/#{request.id}/#{answer}"
      assert_response :not_found, answer
    end
    assert_equal %w[waiting waiting], [ alexs, daniels ].map { _1.reload.status }
  end

  test "a file is opened only from the lesson it was sent for" do
    MediaStore.current = MediaStore::Fake.new
    mine, other = [ lessons(:chloe_today), lessons(:marcus_today) ].map { file(lesson: _1) }
    browser_sign_in(lisa)
    get "/home/lessons/#{mine.lesson_id}/disagree/files/#{mine.id}"
    assert_response :redirect
    get "/home/lessons/#{mine.lesson_id}/disagree/files/#{other.id}"
    assert_response :not_found
    get "/api/v1/coach/lessons/#{mine.lesson_id}/disagreement/files/#{other.id}", headers: auth(:daniel)
    assert_response :not_found
  ensure
    MediaStore.current = MediaStore::Fake.new
  end

  test "a coach answers about a student only in the class the student has the place in" do
    mine = group_class
    other = group_class(at: "2026-12-17 08:00", coach: mei).places.create!(learner: chloe, payer: lisa, status: "cancelled", cancelled_at: now)
    headers = auth(:daniel)
    %w[no_show_reports student_weather].product(%w[agree decline]).each do |about, answer|
      post "/api/v1/coach/group_classes/#{mine.id}/#{about}/#{other.id}/#{answer}", headers: headers, as: :json
      assert_response :not_found, "#{about} #{answer}"
    end
    post "/api/v1/coach/group_classes/#{mine.id}/late_cancels/#{other.id}", params: { counts: true }, headers: headers, as: :json
    assert_response :conflict
    assert_no_match(/Chloe|Lisa/, response.body)
  end

  test "someone who has never written to the coach gets nothing of a chat another person has with them" do
    chat = Conversation.create!(coach_profile: daniel, person: lisa)
    Chat::Post.new(chat, sender: daniel.user, as: "coach", text: "Hi Lisa.", now: now).call
    before = chat.reload.attributes
    users(:marcus).update!(password: "correct-horse")

    browser_sign_in(users(:marcus))
    post "/chat/daniel-reyes/live_ticket"
    assert_response :not_found
    post "/chat/daniel-reyes/report", params: { reason: "Rude" }
    post "/chat/daniel-reyes/block"
    delete "/chat/daniel-reyes/block"

    headers = auth(:marcus)
    app = "/api/v1/student/chats/daniel-reyes"
    post "#{app}/read", headers: headers, as: :json
    assert_response :success
    [ [ :post, "report" ], [ :post, "block" ], [ :delete, "block" ] ].each do |verb, what|
      send(verb, "#{app}/#{what}", params: { reason: "Rude" }, headers: headers, as: :json)
      assert_response :not_found, what
    end
    assert_equal before, chat.reload.attributes
  end

  test "earlier messages are counted back from a message of the same chat, or the latest are shown" do
    lisas, marcuss = [ lisa, users(:marcus) ].map { Conversation.create!(coach_profile: daniel, person: _1) }
    Chat::Post.new(marcuss, sender: daniel.user, as: "coach", text: "Hi Marcus.", now: now - 1.hour).call
    Chat::Post.new(lisas, sender: daniel.user, as: "coach", text: "Hi Lisa.", now: now).call
    other = marcuss.messages.sole
    get "/api/v1/student/chats/daniel-reyes", params: { before: other.id }, headers: auth(:lisa)
    assert_includes response.body, "Hi Lisa."
    get "/api/v1/coach/conversations/#{lisas.id}", params: { before: other.id }, headers: auth(:daniel)
    assert_includes response.body, "Hi Lisa."
  end

  test "what a coach wrote about a student, and their lessons, are on that coach's pages only" do
    StudentNote.create!(coach_profile: daniel, learner: chloe, body: "Daniel's words")
    lessons(:chloe_today).update!(coach_private_note: "Daniel's private words")
    CoachStudent.create!(coach_profile: mei, learner: chloe, payer: lisa, joined_on: Date.new(2026, 12, 1))
    lesson = Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: chloe, payer: lisa, status: "confirmed", rate_cents: 8000, created_via: "chat_card",
                            cancellation_window_hours: 24, starts_at: t("2026-12-20 15:00"), ends_at: t("2026-12-20 16:00"))
    get "/api/v1/coach/students/#{chloe.id}", headers: auth(:other_coach)
    assert_response :success
    page = response.parsed_body
    assert_nil page["note"]
    assert_equal [ lesson.id ], page["coming_up"].map { _1["id"] }
    assert_not_includes response.body, "Daniel's"

    # Read for both coaches' lessons at once.
    both = Coach::PreviousNotes.private_for([ lesson, lessons(:chloe_dec_19) ], now: t("2026-12-12 12:30"))
    assert_equal [ lessons(:chloe_dec_19).id ], both.keys
  end

  test "a holiday one coach set for a student is one from that coach only" do
    day = Date.new(2026, 12, 16)
    holiday = StudentHoliday.create!(learner: chloe, coach_profile: daniel, starts_on: day, ends_on: day, set_by: daniel.user)
    away = -> { [ daniel, mei ].map { StudentHolidays.away_ids([ chloe.id ], _1, day) } }
    assert_equal [ [ chloe.id ], [] ], away.call
    holiday.update!(coach_profile: nil, set_by: lisa)
    assert_equal [ [ chloe.id ], [ chloe.id ] ], away.call
  end

  test "a coach sends a package, or opens a chat, about their own students and lessons" do
    package = Package.create!(coach_profile: daniel, sport: sports(:tennis), hours: 10, price_cents: 72_000)
    CoachStudent.create!(coach_profile: mei, learner: learners(:nina), payer: users(:nina), joined_on: Date.new(2026, 12, 1))
    student = { learner_id: learners(:nina).id, payer_id: users(:nina).id }
    error = assert_raises(Requests::Refused) { PackageLinks::Create.new(daniel, ActionController::Parameters.new(package_id: package.id, student: student)).call }
    assert_equal "link_student", error.code

    # Daniel takes lessons with Mei himself.
    his = Lesson.create!(coach_profile: mei, sport: sports(:tennis), learner: Learner.create!(name: "Daniel Reyes", user: daniel.user), payer: daniel.user, status: "confirmed",
                         rate_cents: 8000, created_via: "chat_card", cancellation_window_hours: 24, starts_at: t("2026-12-20 15:00"), ends_at: t("2026-12-20 16:00"))
    post "/api/v1/coach/conversations", params: { lesson_id: his.id }, headers: auth(:daniel), as: :json
    assert_response :not_found
  end

  test "staff change what belongs to the account whose page they are on" do
    sign_in_approver
    point = mei.penalty_points.create!(reason: "added_by_staff", note: "Late", added_by: User.find_by!(email: "sam@hicoach.app"))
    delete "/admin/coaches/#{daniel.id}/penalty_points/#{point.id}", params: { note: "By mistake" }
    assert_response :not_found
    assert_nil point.reload.removed_at

    package = Package.create!(coach_profile: mei, sport: sports(:tennis), hours: 10, price_cents: 72_000)
    bought = PackagePurchase.create!(package: package, coach_profile: mei, sport: sports(:tennis), payer: lisa, hours: 10, price_cents: 72_000,
                                     payout: package.payout, expiry_weeks: 52, status: "paid")
    refund = bought.card_refunds.create!(amount_cents: 100, status: "failed")
    post "/admin/coaches/#{daniel.id}/removal/refunds/#{refund.id}/again"
    assert_response :not_found
    assert_equal "failed", refund.reload.status

    place = group_class.places.create!(learner: chloe, payer: lisa, status: "confirmed")
    post "/admin/accounts/#{users(:marcus).id}/switch/cover", params: { place_id: place.id }
    assert_response :not_found

    second = User.create!(email: "lisa.new@example.sg", name: "Lisa", password: "correct-horse", roles: %w[student], whatsapp_number: "+6591234567")
    post "/admin/students/#{lisa.id}/old_account", params: { email: second.email }
    join = AccountJoin.sole
    %i[patch delete].each do |verb|
      send(verb, "/admin/students/#{users(:marcus).id}/old_account", params: { join_id: join.id })
      assert_response :not_found, verb
    end
    assert AccountJoin.open.exists?(join.id)
  end
end
