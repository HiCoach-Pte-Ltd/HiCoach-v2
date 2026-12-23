require "test_helper"
require_relative "../../../admin/admin_test_helper"

# Report (a disagreement) with photos and PDFs in the app (piece A10, 3, server part): hicoach.app/home/lessons/<id>/disagree
# as JSON, through Disagreements::Write and Disagreements::Files and Disagreements::Page's sentences. Sat 12 Dec 2026: Lisa
# Moh pays for her daughter Chloe's lesson with Daniel today, 11:00 am to 12:00 pm. Either side can disagree from 12:00 pm
# until Mon 14 Dec, 12:00 pm. Tom Lee is Chloe's father; Marcus and Alex are other families.
class StudentDisagreementApiTest < ActionDispatch::IntegrationTest
  include AdminTestHelper

  def lesson = lessons(:chloe_today)
  def body = response.parsed_body
  def error = body["error"].values_at("code", "message")
  def path(of = lesson) = "/api/v1/student/lessons/#{of.id}/disagreement"
  def files_path(of = lesson) = "#{path(of)}/files"

  CANT_DISAGREE = [ 409, "cant_disagree", "That can't be sent now: it was sent already, or the 48 hours after the lesson are over." ].freeze
  DISAGREE_TEXT = [ 422, "disagree_text", "Say what happened, in up to 1,000 characters." ].freeze
  MEDIA_MISSING = [ 409, "media_missing", "The upload didn't arrive. Try again." ].freeze
  CANT_ADD_FILES = [ 409, "cant_add_files", "Files can't be added to this lesson now." ].freeze
  FILE_COUNT = [ 422, "file_count", "You can add up to 5 files." ].freeze
  FORM_LINES = [ "Say what's wrong with how this lesson was recorded or charged. Daniel sees what you write and can answer. " \
                 "HiCoach then decides, and you're both told.", "You can send this once, until Mon 14 Dec, 12:00 pm." ].freeze
  FILES_LINE = "Screenshots work too. Up to 5 files, 10 MB each. Daniel can open them. Once sent, you can't take them back. " \
               "You can add more until HiCoach decides.".freeze

  setup { @store = MediaStore.current = MediaStore::Fake.new }
  teardown { MediaStore.current = MediaStore::Fake.new }

  def auth(name)
    users(name).update!(password: "correct-horse") if users(name).encrypted_password.blank?
    super
  end

  def screen(of = lesson, headers: auth(:lisa))
    get path(of), headers: headers
    body
  end

  def write(text, file_ids: nil, of: lesson, headers: auth(:lisa))
    post path(of), params: { text: text, file_ids: file_ids }.compact, headers: headers, as: :json
    body
  end

  def add_files(file_ids, of: lesson, headers: auth(:lisa))
    put files_path(of), params: { file_ids: file_ids }, headers: headers, as: :json
    body
  end

  def start(name, content_type, byte_size: 2_000, of: lesson, headers: auth(:lisa))
    post files_path(of), params: { name: name, content_type: content_type, byte_size: byte_size }, headers: headers, as: :json
    body
  end

  def open_file(id, of: lesson, headers: auth(:lisa))
    get "#{files_path(of)}/#{id}", headers: headers
    body
  end

  # Asks where to send the file and "sends" it to the bucket, as the app does; its id.
  def upload(name, content_type, headers: auth(:lisa))
    start(name, content_type, headers: headers)
    assert_response :created
    @store.put(DisagreementFile.find(body.fetch("id")).key, byte_size: 2_000, content_type: content_type)
    body["id"]
  end

  # Daniel's own upload, through the coach API; its id.
  def daniel_upload(name, content_type)
    post "/api/v1/coach/lessons/#{lesson.id}/disagreement/files", params: { name: name, content_type: content_type, byte_size: 2_000 },
                                                                  headers: auth(:daniel), as: :json
    assert_response :created
    @store.put(DisagreementFile.find(body.fetch("id")).key, byte_size: 2_000, content_type: content_type)
    body["id"]
  end

  def lesson_screen(headers: auth(:lisa))
    get "/api/v1/student/lessons/#{lesson.id}", headers: headers
    body
  end

  def link(id) = "https://storage.example.test/#{DisagreementFile.find(id).key}?expires_in=300"

  # Everything writing and adding files can change: the disagreement, the files sent and who was told.
  def changed
    [ Disagreement.order(:id).pluck(:lesson_id, :side, :opened_by_id, :reason, :reply, :replied_by_id),
      DisagreementFile.order(:id).pluck(:id, :disagreement_id, :attached_at), Notification.order(:id).pluck(:user_id, :kind) ]
  end

  def tom_headers
    tom = User.create!(email: "tom@example.sg", name: "Tom Lee", roles: [], password: "correct-horse")
    ParentLinks.accept(ParentLinks.create(users(:lisa), learners(:chloe), now: Time.current), tom, now: Time.current)
    post "/api/v1/sessions", params: { email: tom.email, password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  def stranger_headers
    User.create!(email: "kim@example.sg", name: "Kim Ong", roles: [], password: "correct-horse")
    post "/api/v1/sessions", params: { email: "kim@example.sg", password: "correct-horse" }, as: :json
    bearer(response.parsed_body.fetch("token"))
  end

  def daniel_writes(text = "We played until 12:30.", file_ids: [])
    Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: text, file_ids: file_ids, now: Time.current).call
  end

  def decide(disagreement)
    staff = User.create!(email: "sam@hicoach.app", name: "Sam Staff", roles: [ "admin" ], password: "correct-horse")
    StaffMember.create!(email: staff.email, user: staff, approves_payouts: true)
    Disagreements::Decide.new(disagreement, choice: "unchanged", decision: "The chat shows the lesson ran to 12.", by: staff, now: Time.current).call
  end

  test "the lesson's screen offers Report from the lesson's end for 48 hours" do
    travel_to t("2026-12-12 11:59")
    assert_equal [ nil, nil, nil ], lesson_screen.values_at("report_disagreement", "disagreement", "add_disagreement_files")
    screen
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    write("Daniel left at 11:30.")
    assert_equal CANT_DISAGREE, [ response.status, *error ]

    [ "2026-12-12 12:00", "2026-12-14 11:59" ].each do |at|
      travel_to t(at)
      assert_equal({ "label" => "Report", "api_path" => path }, lesson_screen["report_disagreement"], at)
    end

    travel_to t("2026-12-14 12:00")
    assert_nil lesson_screen["report_disagreement"]
    screen
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    start("a.pdf", "application/pdf")
    assert_equal CANT_ADD_FILES, [ response.status, *error ]
    write("Daniel left at 11:30.")
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    assert_equal [ 0, 0 ], [ Disagreement.count, DisagreementFile.count ]
  end

  test "not while a report still waits for Daniel: Report comes once he has answered" do
    travel_to t("2026-12-12 11:50")
    NoShows::Report.new(users(:lisa), lesson, now: Time.current).call
    travel_to t("2026-12-12 12:30")
    assert_nil lesson_screen["report_disagreement"]
    screen
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    write("Daniel left at 11:30.")
    assert_equal CANT_DISAGREE, [ response.status, *error ]

    NoShows::Answer.new(lesson, agree: false, now: Time.current, by: users(:daniel)).call
    assert_equal "Report", lesson_screen.dig("report_disagreement", "label")
  end

  test "a late cancellation Daniel made because Lisa asked can be reported at once; a free one, or her own, can't" do
    travel_to t("2026-12-12 09:00")
    Lessons::CancelByCoach.new(coach_profiles(:daniel), lesson, reason: "student_asked", scope: "this_lesson", now: Time.current).call
    travel_to t("2026-12-12 09:05")
    assert_equal({ "label" => "Report", "api_path" => path }, lesson_screen["report_disagreement"])
    assert_equal "Report a problem with this lesson", screen.dig("disagree", "title")
    travel_to t("2026-12-14 12:00")
    assert_nil lesson_screen["report_disagreement"]
  end

  test "Lisa's own late cancellation, and one of Daniel's that cost nothing, can't be reported" do
    travel_to t("2026-12-12 09:00")
    Lessons::CancelByStudent.new(users(:lisa), lesson, scope: "this_lesson", now: Time.current).call
    assert lesson.reload.cancellation.charged?
    assert_nil lesson_screen["report_disagreement"]
    screen
    assert_equal CANT_DISAGREE, [ response.status, *error ]

    other = lessons(:chloe_dec_19)
    Lessons::CancelByCoach.new(coach_profiles(:daniel), other, reason: "other", scope: "this_lesson", now: Time.current).call
    get "/api/v1/student/lessons/#{other.id}", headers: auth(:lisa)
    assert_nil body["report_disagreement"]
    write("Daniel cancelled.", of: other)
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    assert_equal 0, Disagreement.count
  end

  test "the screen is hicoach.app's form: the lesson's top, what happens next, the field's limit, the file rules" do
    travel_to t("2026-12-12 12:30")
    get lesson_screen["report_disagreement"]["api_path"], headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_disagreement.json", body
    assert_equal [ lesson.id, "Today, 11:00 am", "Chloe's backhand with Daniel", "Chloe, 1 h", "Daniel" ],
                 body.values_at("id", "when", "about", "who").push(body.dig("coach", "first_name"))
    assert_nil body["disagreement"]
    assert_equal({ "label" => "Report", "title" => "Report a problem with this lesson", "lines" => FORM_LINES, "field" => "What happened?",
                   "max_length" => 1000, "files" => { "label" => "Add photos or PDFs", "line" => FILES_LINE, "left" => 5,
                                                      "max_bytes" => 10.megabytes } }, body["disagree"])
    assert_equal [ files_path, "Send", "Back to the lesson" ], body.values_at("files_api_path", "button", "back_label")
    assert_equal 0, Disagreement.count
  end

  test "Lisa writes with no files: hicoach.app's notice, and the lesson then shows what she wrote" do
    travel_to t("2026-12-12 12:30")
    write("Daniel left at 11:30.\n<b>Really</b>")
    assert_response :ok
    assert_equal "Sent. Daniel is told, and HiCoach looks into it.", body["notice"]
    lesson_json = body["lesson"]
    assert_equal({ "title" => "Disagreement", "line" => "Daniel is told and can send their side. Then HiCoach decides.",
                   "messages" => [ { "label" => "You wrote", "text" => "Daniel left at 11:30.\n<b>Really</b>", "files" => [] } ] },
                 lesson_json["disagreement"])
    assert_nil lesson_json["report_disagreement"]
    assert_equal({ "label" => "Add photos or PDFs", "api_path" => path }, lesson_json["add_disagreement_files"])
    assert_equal lesson_json, lesson_screen
    assert_equal [ "student", users(:lisa), "Daniel left at 11:30.\n<b>Really</b>" ],
                 lesson.reload.disagreement.then { [ _1.side, _1.opened_by, _1.reason ] }
    assert_equal [ [ users(:daniel).id, "lesson_disagreed" ] ], Notification.pluck(:user_id, :kind)
  end

  test "Lisa sends a photo and a PDF with her words; the screen then shows them, and that she can add 3 more" do
    travel_to t("2026-12-12 12:30")
    start("IMG_2041.HEIC.jpg", "image/jpeg")
    assert_response :created
    assert_matches_example "student_disagreement_upload.json", body
    assert_equal({ "Content-Type" => "image/jpeg", "x-goog-content-length-range" => "0,#{10.megabytes}", "x-goog-if-generation-match" => "0" }, body["headers"])
    photo = body["id"]
    @store.put(DisagreementFile.find(photo).key, byte_size: 2_000, content_type: "image/jpeg")
    travel 1.minute
    pdf = upload("court-booking.pdf", "application/pdf")

    write("Daniel left at 11:30.", file_ids: [ pdf, photo ])
    assert_response :ok
    assert_matches_example "student_disagreement_sent.json", body
    assert_equal [ { "id" => photo, "label" => "Photo 1", "api_path" => "#{files_path}/#{photo}" },
                   { "id" => pdf, "label" => "court-booking.pdf", "api_path" => "#{files_path}/#{pdf}" } ],
                 body.dig("lesson", "disagreement", "messages", 0, "files")

    travel_to t("2026-12-12 13:00")
    get body.dig("lesson", "add_disagreement_files", "api_path"), headers: auth(:lisa)
    assert_response :ok
    assert_matches_example "student_disagreement_written.json", body
    assert_nil body["disagree"]
    assert_equal({ "label" => "Add photos or PDFs", "left" => 3, "max_bytes" => 10.megabytes,
                   "line" => "Screenshots work too. You can add 3 more, 10 MB each. Daniel can open them. Once sent, you can't take them back." },
                 body.dig("disagreement", "add_files"))
    assert_equal [ "Photo 1", "court-booking.pdf" ], body.dig("disagreement", "messages", 0, "files").pluck("label")
  end

  test "sent twice by a bad connection: it answers as the first time, and nothing is written or told twice" do
    travel_to t("2026-12-12 12:30")
    pdf = upload("court-booking.pdf", "application/pdf")
    write("Daniel left at 11:30.", file_ids: [ pdf ])
    assert_response :ok
    assert_same_when_sent_again
    tom = tom_headers
    before = changed

    # Other words, another file, or the other parent: refused.
    write("Daniel left at 11:40.", file_ids: [])
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    write("Daniel left at 11:30.", file_ids: [ SecureRandom.uuid ])
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    write("Daniel left at 11:30.", headers: tom)
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    assert_equal before, changed
  end

  test "files added after the words: Daniel is told each time, and the same files sent again add nothing" do
    travel_to t("2026-12-12 12:30")
    write("Daniel left at 11:30.")
    travel_to t("2026-12-12 18:00")
    photo = upload("IMG_1.jpg", "image/jpeg")
    add_files([ photo ])
    assert_response :ok
    assert_matches_example "student_disagreement_sent.json", body
    assert_equal "Added. Daniel is told.", body["notice"]
    assert_equal [ "Photo 1" ], body.dig("lesson", "disagreement", "messages", 0, "files").pluck("label")
    assert_equal 1, Notification.where(user: users(:daniel), kind: "lesson_disagreement_files_added").count
    assert_same_when_sent_again
    before = changed

    add_files([ photo, SecureRandom.uuid ])
    assert_equal MEDIA_MISSING, [ response.status, *error ]
    assert_equal before, changed
    assert_equal 4, screen.dig("disagreement", "add_files", "left")
  end

  test "Lisa, Tom, Daniel and staff open a file by a 5-minute link; a stranger and another family can't" do
    travel_to t("2026-12-12 12:30")
    pdf = upload("court-booking.pdf", "application/pdf")
    write("Daniel left at 11:30.", file_ids: [ pdf ])

    open_file(pdf)
    assert_response :ok
    assert_matches_example "student_disagreement_file.json", body
    assert_equal link(pdf), body["url"]
    assert_equal link(pdf), open_file(pdf, headers: tom_headers)["url"]
    get "/api/v1/coach/lessons/#{lesson.id}/disagreement/files/#{pdf}", headers: auth(:daniel)
    assert_equal link(pdf), body["url"]
    sign_in_staff
    get file_admin_disagreements_path(pdf)
    assert_redirected_to link(pdf)

    [ stranger_headers, auth(:marcus), auth(:alex), auth(:other_coach), auth(:daniel) ].each do |headers|
      open_file(pdf, headers: headers)
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
      assert_not_includes response.body, DisagreementFile.find(pdf).key
    end
    get "/api/v1/coach/lessons/#{lesson.id}/disagreement/files/#{pdf}", headers: auth(:other_coach)
    assert_response :not_found
  end

  test "a file not sent on this lesson isn't opened: an upload not sent yet, and one sent on another lesson" do
    travel_to t("2026-12-12 12:30")
    unsent = upload("court-booking.pdf", "application/pdf")
    open_file(unsent)
    assert_equal [ 404, "not_found", "That file isn't there any more." ], [ response.status, *error ]

    alex = lessons(:alex_sun)
    alex_disagreement = Disagreement.create!(lesson: alex, side: "student", opened_by: users(:alex), opened_at: Time.current, reason: "Late.")
    theirs = DisagreementFile.create!(lesson: alex, disagreement: alex_disagreement, attached_at: Time.current, uploaded_by: users(:alex),
                                      side: "student", key: "disagreements/#{alex.id}/x.pdf", name: "receipt.pdf", content_type: "application/pdf")
    write("Daniel left at 11:30.")
    open_file(theirs.id)
    assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    open_file("not-an-id")
    assert_equal [ 404, "not_found" ], [ response.status, error.first ]
  end

  test "when Daniel wrote first: his words and files above the form, Lisa opens his file, and her answer is the reply" do
    travel_to t("2026-12-12 12:30")
    photo = daniel_upload("IMG_1.jpg", "image/jpeg")
    daniel_writes(file_ids: [ photo ])

    travel_to t("2026-12-13 09:00")
    assert_equal({ "label" => "Send your side", "api_path" => path }, lesson_screen["report_disagreement"])
    assert_equal "Daniel disagrees about this lesson. Send your side, then HiCoach decides.", body.dig("disagreement", "line")
    screen
    assert_matches_example "student_disagreement.json", body
    assert_equal [ "Send your side", "Your side",
                   [ "Daniel sees what you write. HiCoach then decides with both sides, and you're both told.", "You can send this once." ] ],
                 body["disagree"].values_at("label", "title", "lines")
    assert_equal [ { "label" => "Daniel wrote", "text" => "We played until 12:30.",
                     "files" => [ { "id" => photo, "label" => "Photo 1", "api_path" => "#{files_path}/#{photo}" } ] } ],
                 body.dig("disagreement", "messages")
    assert_nil body.dig("disagreement", "add_files")
    assert_equal link(photo), open_file(photo)["url"]

    write("We stopped at 12.")
    assert_response :ok
    assert_equal [ "Daniel wrote", "You wrote" ], body.dig("lesson", "disagreement", "messages").pluck("label")
    assert_equal "HiCoach has both sides and decides next.", body.dig("lesson", "disagreement", "line")
    assert_equal [ "We stopped at 12.", users(:lisa) ], lesson.reload.disagreement.then { [ _1.reply, _1.replied_by ] }
    assert_equal 1, Notification.where(user: users(:daniel), kind: "lesson_disagreement_answered").count
  end

  test "Daniel sees Lisa's words and files in his app, and staff on the admin Disagreements page" do
    travel_to t("2026-12-12 12:30")
    photo = upload("IMG_1.jpg", "image/jpeg")
    write("Daniel left at 11:30.", file_ids: [ photo ])

    get "/api/v1/coach/lessons/#{lesson.id}", headers: auth(:daniel)
    assert_equal [ { "label" => "Lisa wrote", "text" => "Daniel left at 11:30.", "files" => [ { "id" => photo, "label" => "Photo 1" } ] } ],
                 body.dig("disagreement", "messages")
    assert_equal "Send your side", body.dig("disagree", "label")

    sign_in_staff
    get admin_disagreements_path
    text = CGI.unescapeHTML(response.body)
    [ "Chloe with Daniel Reyes, Sat 12 Dec 2026, 11:00 am", "Lisa Moh", "Daniel left at 11:30." ].each { assert_includes text, _1 }
    assert_includes response.body, file_admin_disagreements_path(photo)
  end

  test "once HiCoach decides: the screen shows the decision, nothing more can be sent or added" do
    travel_to t("2026-12-12 12:30")
    write("Daniel left at 11:30.")
    photo = upload("IMG_1.jpg", "image/jpeg")
    travel_to t("2026-12-13 10:00")
    decide(lesson.reload.disagreement)

    screen
    assert_response :ok
    assert_equal [ "HiCoach looked into it and the lesson stays as it is.", nil, nil, nil ],
                 [ body.dig("disagreement", "line"), body.dig("disagreement", "add_files"), body["disagree"], body["button"] ]
    assert_equal [ "You wrote", "HiCoach wrote" ], body.dig("disagreement", "messages").pluck("label")
    assert_equal [ nil, nil ], lesson_screen.values_at("report_disagreement", "add_disagreement_files")
    before = changed

    add_files([ photo ])
    assert_equal CANT_ADD_FILES, [ response.status, *error ]
    start("a.pdf", "application/pdf")
    assert_equal CANT_ADD_FILES, [ response.status, *error ]
    write("And another thing.")
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    assert_equal before, changed
  end

  test "decided before Lisa answered Daniel: she sees both, and her answer is refused" do
    travel_to t("2026-12-12 12:30")
    decide(daniel_writes)
    assert_equal [ "Daniel wrote", "HiCoach wrote" ], screen.dig("disagreement", "messages").pluck("label")
    assert_nil body["disagree"]
    write("We stopped at 12.")
    assert_equal CANT_DISAGREE, [ response.status, *error ]
    assert_nil lesson.reload.disagreement.reply
  end

  test "words that can't be sent are refused and change nothing: none, too long, not text; NUL characters are dropped" do
    travel_to t("2026-12-12 12:30")
    [ " ", "a" * 1001, { "a" => "b" }, [ "Daniel left." ], 12, nil ].each do |text|
      post path, params: { text: text }, headers: auth(:lisa), as: :json
      assert_equal DISAGREE_TEXT, [ response.status, *error ], text.inspect
    end
    assert_equal 0, Disagreement.count

    write("Daniel left \u0000at 11:30.")
    assert_response :ok
    assert_equal "Daniel left at 11:30.", lesson.reload.disagreement.reason
  end

  test "files that can't be taken: too many, too large, another kind, not arrived, or not Lisa's own upload" do
    travel_to t("2026-12-12 12:30")
    start("a.docx", "application/msword")
    assert_equal [ 422, "file_type", "Pick a JPG or PNG photo, or a PDF." ], [ response.status, *error ]
    start("big.pdf", "application/pdf", byte_size: 10.megabytes + 1)
    assert_equal [ 422, "file_size", "A file can be up to 10 MB." ], [ response.status, *error ]
    start("a.pdf", "application/pdf", byte_size: { "a" => 1 })
    assert_equal [ 422, "file_size" ], [ response.status, error.first ]

    six = Array.new(6) { upload("p#{_1}.jpg", "image/jpeg") }
    write("Daniel left at 11:30.", file_ids: six)
    assert_equal FILE_COUNT, [ response.status, *error ]

    start("never-sent.pdf", "application/pdf")
    write("Daniel left at 11:30.", file_ids: [ body["id"] ])
    assert_equal MEDIA_MISSING, [ response.status, *error ]

    daniels = daniel_upload("IMG_9.jpg", "image/jpeg")
    toms = upload("IMG_8.jpg", "image/jpeg", headers: tom_headers)
    [ daniels, toms, SecureRandom.uuid, { "id" => six.first } ].each do |id|
      write("Daniel left at 11:30.", file_ids: [ id ])
      assert_equal MEDIA_MISSING, [ response.status, *error ], id.inspect
    end
    write("Daniel left at 11:30.", file_ids: "not-a-list")
    assert_equal MEDIA_MISSING, [ response.status, *error ]
    assert_equal 0, Disagreement.count

    write("Daniel left at 11:30.", file_ids: six.first(5))
    assert_response :ok
    start("one-more.pdf", "application/pdf")
    assert_equal FILE_COUNT, [ response.status, *error ]
    assert_nil screen.dig("disagreement", "add_files")
    assert_equal [ daniels ], DisagreementFile.where(side: "coach").pluck(:id)
    assert_nil DisagreementFile.find(daniels).disagreement_id
  end

  test "another lesson's upload can't be sent with this one" do
    travel_to t("2026-12-12 12:30")
    other = lessons(:chloe_dec_19)
    id = DisagreementFile.create!(lesson: other, uploaded_by: users(:lisa), side: "student", key: "disagreements/#{other.id}/x.pdf",
                                  name: "x.pdf", content_type: "application/pdf").id
    @store.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: "application/pdf")
    write("Daniel left at 11:30.", file_ids: [ id ])
    assert_equal MEDIA_MISSING, [ response.status, *error ]
    assert_equal 0, Disagreement.count
  end

  test "with no bucket, uploads and opening say so" do
    travel_to t("2026-12-12 12:30")
    pdf = upload("court-booking.pdf", "application/pdf")
    write("Daniel left at 11:30.", file_ids: [ pdf ])
    MediaStore.current = nil
    start("a.pdf", "application/pdf")
    assert_equal [ 503, "media_unavailable", "Uploads aren't working right now. Try again soon." ], [ response.status, *error ]
    open_file(pdf)
    assert_equal [ 503, "media_unavailable" ], [ response.status, error.first ]
  end

  test "Tom, Chloe's father, can write and add files too, and Lisa's lesson says it was Tom" do
    travel_to t("2026-12-12 12:30")
    headers = tom_headers
    assert_equal "Report a problem with this lesson", screen(headers: headers).dig("disagree", "title")
    write("Daniel left at 11:30.", headers: headers)
    assert_response :ok
    assert_equal "You wrote", body.dig("lesson", "disagreement", "messages", 0, "label")
    assert_equal "Tom wrote", lesson_screen.dig("disagreement", "messages", 0, "label")
    add_files([ upload("IMG_1.jpg", "image/jpeg", headers: headers) ], headers: headers)
    assert_response :ok
  end

  test "another family's lesson, a booking that became a group class, a coach's login and an id that is no lesson are not found; signed out is 401" do
    marcus = lessons(:marcus_today)
    travel_to t("2026-12-12 12:30")
    calls = lambda do |of, headers|
      [ -> { screen(of, headers: headers) }, -> { write("Hello.", of: of, headers: headers) },
        -> { start("a.pdf", "application/pdf", of: of, headers: headers) }, -> { add_files([ SecureRandom.uuid ], of: of, headers: headers) },
        -> { open_file(SecureRandom.uuid, of: of, headers: headers) } ]
    end
    calls.call(marcus, auth(:lisa)).each do |call|
      call.call
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    end
    [ :alex, :daniel, :other_coach ].each do |name|
      calls.call(lesson, auth(name)).each do |call|
        call.call
        assert_equal [ 404, "not_found" ], [ response.status, error.first ], name
      end
    end
    get "/api/v1/student/lessons/#{SecureRandom.uuid}/disagreement", headers: auth(:lisa)
    assert_response :not_found
    calls.call(lesson, {}).each do |call|
      call.call
      assert_response :unauthorized
    end
    assert_equal [ 0, 0 ], [ Disagreement.count, DisagreementFile.count ]

    lesson.update_column(:status, "class_made")
    calls.call(lesson, auth(:lisa)).each do |call|
      call.call
      assert_equal [ 404, "not_found" ], [ response.status, error.first ]
    end
    assert_equal [ 0, 0 ], [ Disagreement.count, DisagreementFile.count ]
  end
end
