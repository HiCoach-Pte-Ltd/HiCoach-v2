require "test_helper"
require_relative "admin/admin_test_helper"

# Lisa and Daniel disagree about whether he came to a group class, through every door: hicoach.app, the app, the coach's
# app and the admin panel (GroupClasses::DisagreementsTest has the rules and the money). Daniel's 1-hour class is on Wed
# 16 Dec at 8:00 am; Lisa has a place in it for Chloe, and Marcus has one. Lisa reported at 8:12 that Daniel didn't show
# up, and Daniel said he was there.
class ClassDisagreementTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lisa = users(:lisa)
  def daniel = users(:daniel)
  def body = response.parsed_body
  def text = CGI.unescapeHTML(response.body)
  def place = @class.places.find_by!(learner: learners(:chloe))
  def page = "/home/classes/#{place.id}/disagree"
  def class_page = "/g/#{@class.shared_code}"
  def api = "/api/v1/student/group_classes/#{@class.id}/disagreements/#{place.id}"
  def coach_api = "/api/v1/coach/group_classes/#{@class.id}/disagreements/#{place.id}"

  setup do
    travel_to t("2026-12-12 08:45")
    CoachSport.create!(coach_profile: coach_profiles(:daniel), sport: sports(:tennis), hourly_rate_cents: 8000)
    params = { starts_at: "2026-12-16T08:00:00+08:00", duration_minutes: 60, location_name: "Kallang Tennis Centre", capacity: 4,
               min_students: 1, title: "Beginners' clinic", rates: (1..4).map { { students: _1, hourly_rate_cents: 5000 } } }
    @class = GroupClasses::Create.new(coach_profiles(:daniel), ActionController::Parameters.new(params), now: Time.current).call
    GroupClasses::Join.new(@class, lisa, now: Time.current, child_names: [ "Chloe" ]).call
    GroupClasses::Join.new(@class, users(:marcus), now: Time.current, myself: true).call
    travel_to t("2026-12-16 08:12")
    NoShows::Report.new(lisa, place, now: Time.current).call
    answer(false)
    travel_to t("2026-12-16 09:30")
  end

  teardown { MediaStore.current = MediaStore::Fake.new }

  def answer(agree) = NoShows::Answer.new(place, agree: agree, now: Time.current, by: daniel).call

  def write(side, words)
    Disagreements::Write.new(place, user: side == "coach" ? daniel : lisa, side: side, text: words, now: Time.current).call
  end

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def sign_in_on_the_web(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    post "/auth/password", params: { email: users(name).email, password: "correct-horse", return_to: "/home" }
  end

  # Asks where to send the file, as the page or the app does, and "sends" it; its id.
  def upload(path, name = "gate.jpg", **more)
    post path, params: { name: name, content_type: "image/jpeg", byte_size: 2_000 }, as: :json, **more
    assert_response :created
    body.fetch("id").tap { MediaStore.current.put(DisagreementFile.find(_1).key, byte_size: 2_000, content_type: "image/jpeg") }
  end

  test "on hicoach.app Lisa reports it from the class's page with a photo, and it goes back there" do
    MediaStore.current = MediaStore::Fake.new
    sign_in_on_the_web(:lisa)
    get class_page
    assert_includes text, "Daniel says the class went ahead, so Chloe's place is charged in full, unless another report is still open."
    assert_not_includes text, "If that's not right"
    assert_includes response.body, %(href="#{page}">Report)
    get page
    assert_response :ok
    [ "Report a problem with Chloe's place in this class", "Say what's wrong with how Chloe's place in this class was recorded or charged. Daniel sees what you write and can answer.",
      "You can send this once, until Fri 18 Dec, 9:00 am.", "Back to the class", %(data-path="#{page}/files") ].each { assert_includes text, _1 }

    photo = upload("#{page}/files")
    post page, params: { text: "Nobody was at the court.", file_ids: [ photo ] }
    assert_redirected_to class_page
    follow_redirect!
    [ "Sent. Daniel is told, and HiCoach looks into it.", "Disagreement about Chloe's place", "Nobody was at the court.", %(href="#{page}/files/#{photo}"),
      %(href="#{page}/files">Add photos or PDFs) ].each { assert_includes text, _1 }
    assert_not_includes response.body, %(href="#{page}">Report)

    get "#{page}/files"
    assert_includes text, "You can add 4 more, 10 MB each."
    put "#{page}/files", params: { file_ids: [ upload("#{page}/files", "court.jpg") ] }
    assert_redirected_to class_page
    get "#{page}/files/#{photo}"
    assert_redirected_to "https://storage.example.test/#{DisagreementFile.find(photo).key}?expires_in=300"
    post page, params: { text: "Again." }
    assert_equal 1, Disagreement.count
  end

  test "Daniel disagrees first: Lisa finds it on her Home and answers on hicoach.app" do
    place.no_show_report.update!(status: "accepted")
    write("coach", "I was on court 3.")
    sign_in_on_the_web(:lisa)
    get "/home"
    assert_includes text, "Daniel disagrees. Send your side."
    get class_page
    assert_includes response.body, %(href="#{page}">Send your side)
    get page
    [ "Your side", "Daniel wrote", "I was on court 3." ].each { assert_includes text, _1 }
    post page, params: { text: "He wasn't." }
    follow_redirect!
    assert_includes text, "HiCoach has both sides and decides next."
  end

  test "another family, another coach and a place given up are turned away" do
    sign_in_on_the_web(:marcus)
    get page
    assert_response :not_found
    post page, params: { text: "Mine." }
    assert_response :not_found
    get api, headers: auth(:marcus)
    assert_response :not_found
    post coach_api, params: { text: "Mine." }, headers: auth(:other_coach), as: :json
    assert_response :not_found
    # The right place by the wrong class.
    get "/api/v1/student/group_classes/#{SecureRandom.uuid}/disagreements/#{place.id}", headers: auth(:lisa)
    assert_response :not_found
    place.update_columns(status: "cancelled", cancelled_at: Time.current)
    get api, headers: auth(:lisa)
    assert_response :not_found
    assert_equal 0, Disagreement.count
  end

  test "in the app Lisa reports it with a photo, and Daniel answers from the class" do
    MediaStore.current = MediaStore::Fake.new
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:lisa)
    assert_equal [ [], [ { "place_id" => place.id, "label" => "Report", "api_path" => api } ] ], body.values_at("disagreements", "report_disagreement")
    get api, headers: auth(:lisa)
    assert_matches_example "student_disagreement.json", body
    assert_equal [ @class.id, "Report a problem with Chloe's place in this class", "#{api}/files", "Back to the class" ],
                 [ body["id"], body.dig("disagree", "title"), *body.values_at("files_api_path", "back_label") ]
    photo = upload("#{api}/files", headers: auth(:lisa))
    post api, params: { text: "Nobody was at the court.", file_ids: [ photo ] }, headers: auth(:lisa), as: :json
    assert_equal "Sent. Daniel is told, and HiCoach looks into it.", body["notice"]
    shown = body.dig("group_class", "disagreements").sole
    assert_equal [ "Disagreement about Chloe's place", nil, { "place_id" => place.id, "label" => "Add photos or PDFs", "api_path" => api } ],
                 shown.values_at("title", "report", "add_files_button")
    assert_equal [ { "id" => photo, "label" => "Photo 1", "api_path" => "#{api}/files/#{photo}" } ], shown["messages"].sole["files"]
    assert_empty body.dig("group_class", "report_disagreement")
    get "#{api}/files/#{photo}", headers: auth(:lisa)
    assert_match(/expires_in=300/, body["url"])

    get "/api/v1/coach/requests", headers: auth(:daniel)
    assert_equal [ place.id, @class.id, "Nobody was at the court." ], body["class_disagreements"].sole.then { [ _1["id"], _1.dig("group_class", "id"), _1["text"] ] }
    get "/api/v1/coach/group_classes/#{@class.id}", headers: auth(:daniel)
    row = body.dig("group_class", "no_show_reports").sole
    assert_equal [ "Send your side", "Disagreement about Chloe's place" ], [ row.dig("disagree", "label"), row.dig("disagreement", "title") ]
    get "#{coach_api}/files/#{photo}", headers: auth(:daniel)
    assert_match(/expires_in=300/, body["url"])
    post coach_api, params: { text: "I was on court 3." }, headers: auth(:daniel), as: :json
    assert_response :ok
    row = body.dig("group_class", "no_show_reports").sole
    assert_equal [ nil, [ "Lisa wrote", "You wrote" ] ], [ row["disagree"], row.dig("disagreement", "messages").pluck("label") ]
    put "#{coach_api}/files", params: { file_ids: [ upload("#{coach_api}/files", headers: auth(:daniel)) ] }, headers: auth(:daniel), as: :json
    assert_response :ok
    post coach_api, params: { text: "And more." }, headers: auth(:daniel), as: :json
    assert_equal [ 409, "cant_disagree", Copy.refusal("class_cant_disagree") ], [ response.status, *body["error"].values_at("code", "message") ]
  end

  test "staff read both sides, give the S$50 back and see it among the decided ones" do
    with_payments do |fake|
      give_card(lisa)
      Payments::ClassHold.new(place, now: Time.current).call
      ClassPaymentsJob.perform_now
      write("student", "Nobody was at the court.")
      write("coach", "I was on court 3.")
      sign_in_approver
      get admin_disagreements_path
      [ "Disagreements (1)", "Chloe with Daniel Reyes, a place in a group class, Wed 16 Dec 2026, 8:00 am", "Reported that the coach didn't show up: the coach said no",
        "S$50 charged to Lisa Moh's card", "S$47.20 waits for Daniel Reyes", "Nobody was at the court.", "I was on court 3.",
        "Give back 1 h (all of it): S$50 to Lisa's card" ].each { assert_includes text.squish, _1 }
      assert_select "a[href='#{admin_group_class_path(@class)}']", "The class's history"

      fake.refuse_refund = true
      perform_enqueued_jobs(only: CardRefundsJob) do
        post decide_admin_disagreement_path(place.disagreement), params: { choice: "refunded-60", decision: "The gate camera shows it." }
      end
      follow_redirect!
      [ "for the class with Daniel Reyes on Wed 16 Dec 2026, 8:00 am", "Send it again", "Group class", "S$50 to the card" ].each { assert_includes text.squish, _1 }
      fake.refuse_refund = false
      post refund_again_admin_disagreement_path(place.disagreement, refund_id: CardRefund.sole.id)
      CardRefundsJob.perform_now
      assert_equal [ 5000 ], fake.refunds.values.map { _1[:amount_cents] }
      get admin_group_class_path(@class)
      [ "Disagreement opened by the student, Chloe's place", "Nobody was at the court.", "HiCoach's decision (Sam Staff), Chloe's place" ].each { assert_includes text, _1 }
    end
  end

  test "Marcus pressed nothing during the class: he reports it after it, and Daniel and staff read that" do
    marcus = @class.places.find_by!(payer: users(:marcus))
    sign_in_on_the_web(:marcus)
    get class_page
    assert_includes response.body, %(href="/home/classes/#{marcus.id}/disagree">Report)
    get "/home/classes/#{marcus.id}/disagree"
    [ "Report a problem with this class", "You can send this once, until Fri 18 Dec, 9:00 am." ].each { assert_includes text, _1 }
    post "/home/classes/#{marcus.id}/disagree", params: { text: "The court was empty." }
    follow_redirect!
    [ "Sent. Daniel is told, and HiCoach looks into it.", "The court was empty." ].each { assert_includes text, _1 }

    get "/api/v1/coach/requests", headers: auth(:daniel)
    assert_equal [ [ marcus.id, "Marcus disagrees about this class. Send your side, then HiCoach decides." ] ], body["class_disagreements"].map { [ _1["id"], _1["line"] ] }
    get "/api/v1/coach/group_classes/#{@class.id}", headers: auth(:daniel)
    row = body.dig("group_class", "no_show_reports").find { _1["id"] == marcus.id }
    assert_equal [ "Marcus reported a problem after the class.", nil, "Send your side" ], [ *row.values_at("line", "answer_by_line"), row.dig("disagree", "label") ]
    post "/api/v1/coach/group_classes/#{@class.id}/disagreements/#{marcus.id}", params: { text: "I was on court 3." }, headers: auth(:daniel), as: :json
    assert_response :ok

    sign_in_approver
    get admin_disagreements_path
    [ "Reported that the coach didn't show up: nobody did during the class", "The court was empty.", "I was on court 3." ].each { assert_includes text.squish, _1 }
    get admin_group_class_path(@class)
    [ "Coach didn't show up, reported by Lisa Moh for Chloe's place", "Disagreement opened by the student, #{marcus.learner.name}'s place" ].each { assert_includes text, _1 }
  end

  test "in the app Marcus reports it after the class, and not once the 48 hours are over" do
    marcus = @class.places.find_by!(payer: users(:marcus))
    path = "/api/v1/student/group_classes/#{@class.id}/disagreements/#{marcus.id}"
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_equal [ { "place_id" => marcus.id, "label" => "Report", "api_path" => path } ], body["report_disagreement"]
    travel_to t("2026-12-18 09:01")
    get "/api/v1/student/group_classes/#{@class.id}", headers: auth(:marcus)
    assert_empty body["report_disagreement"]
    post path, params: { text: "The court was empty." }, headers: auth(:marcus), as: :json
    assert_equal [ 409, "cant_disagree" ], [ response.status, body.dig("error", "code") ]
    travel_to t("2026-12-18 08:59")
    post path, params: { text: "The court was empty." }, headers: auth(:marcus), as: :json
    assert_equal "Sent. Daniel is told, and HiCoach looks into it.", body["notice"]
  end

  test "staff leave a place as it is, and the notice says so" do
    write("student", "Nobody was at the court.")
    sign_in_approver
    post decide_admin_disagreement_path(place.disagreement), params: { choice: "unchanged", decision: "The camera shows Daniel." }
    follow_redirect!
    assert_includes text, "Decided: the place in the class stays as it is. Both sides are told."
  end
end
