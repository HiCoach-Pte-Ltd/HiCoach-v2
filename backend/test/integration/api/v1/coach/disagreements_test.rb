require "test_helper"

# Daniel disagrees about Chloe's lesson, today 11:00 am to 12:00 pm, or answers Lisa, in the coach app.
class CoachDisagreementsApiTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def path = "/api/v1/coach/lessons/#{lesson.id}"

  def details(at: "2026-12-12 12:30")
    travel_to(t(at)) { get path, headers: auth(:daniel) }
    response.parsed_body
  end

  def send_text(text, as: :daniel, at: "2026-12-12 12:40")
    travel_to(t(at)) { post "#{path}/disagreement", params: { text: text }, headers: auth(as), as: :json }
  end

  test "the form is offered from the lesson's end, and sending it shows what he wrote" do
    assert_nil details(at: "2026-12-12 11:30")["disagree"]
    body = details
    assert_nil body["disagreement"]
    assert_equal({ "label" => "Report", "title" => "Report a problem with this lesson",
                   "lines" => [ "Say what's wrong with how this lesson was recorded or charged. Lisa sees what you write and can answer. " \
                                "HiCoach then decides, and you're both told.", "You can send this once, until Mon 14 Dec, 12:00 pm." ],
                   "field" => "What happened?", "max_length" => 1000,
                   "files" => { "label" => "Add photos or PDFs", "left" => 5, "max_bytes" => 10.megabytes,
                                "line" => "Screenshots work too. Up to 5 files, 10 MB each. Lisa can open them. Once sent, you can't take " \
                                          "them back. You can add more until HiCoach decides." } }, body["disagree"])

    send_text("We played until 12:30.")
    assert_response :ok
    body = response.parsed_body
    assert_nil body["disagree"]
    assert_equal({ "title" => "Disagreement", "line" => "Lisa is told and can send their side. Then HiCoach decides.",
                   "messages" => [ { "label" => "You wrote", "text" => "We played until 12:30.", "files" => [] } ],
                   "add_files" => { "label" => "Add photos or PDFs", "left" => 5, "max_bytes" => 10.megabytes,
                                    "line" => "Screenshots work too. You can add 5 more, 10 MB each. Lisa can open them. Once sent, you can't take " \
                                              "them back." } }, body["disagreement"])

    assert_same_when_sent_again(at: t("2026-12-12 12:41"))
    send_text("Again.")
    assert_response :conflict
    assert_equal "cant_disagree", response.parsed_body.dig("error", "code")
  end

  test "he answers Lisa with the same call" do
    travel_to(t("2026-12-12 12:30")) { Disagreements::Write.new(lesson, user: users(:lisa), side: "student", text: "Daniel left at 11:30.", now: Time.current).call }
    assert_equal [ "Send your side", "Your side" ], details["disagree"].values_at("label", "title")
    send_text("We finished at 12.")
    assert_response :ok
    assert_equal [ "Lisa wrote", "You wrote" ], response.parsed_body.dig("disagreement", "messages").pluck("label")
    assert_same_when_sent_again(at: t("2026-12-12 12:41"))
  end

  test "he sends a PDF with his words, adds a photo later, and opens them" do
    store = MediaStore.current = MediaStore::Fake.new
    pdf = upload(store, "court-booking.pdf", "application/pdf")
    travel_to(t("2026-12-12 12:40")) do
      post "#{path}/disagreement", params: { text: "We played until 12:30.", file_ids: [ pdf ] }, headers: auth(:daniel), as: :json
    end
    assert_response :ok
    assert_equal [ { "id" => pdf, "label" => "court-booking.pdf" } ], response.parsed_body.dig("disagreement", "messages", 0, "files")
    assert_same_when_sent_again(at: t("2026-12-12 12:41"))

    photo = upload(store, "IMG_1.jpg", "image/jpeg")
    travel_to(t("2026-12-12 18:00")) do
      put "#{path}/disagreement/files", params: { file_ids: [ photo ] }, headers: auth(:daniel), as: :json
    end
    assert_response :ok
    assert_equal [ "court-booking.pdf", "Photo 1" ], response.parsed_body.dig("disagreement", "messages", 0, "files").pluck("label")
    assert_equal 3, response.parsed_body.dig("disagreement", "add_files", "left")
    assert_same_when_sent_again(at: t("2026-12-12 18:01"))

    get "#{path}/disagreement/files/#{pdf}", headers: auth(:daniel)
    assert_response :ok
    assert_equal "https://storage.example.test/#{DisagreementFile.find(pdf).key}?expires_in=300", response.parsed_body["url"]
    get "#{path}/disagreement/files/#{pdf}", headers: auth(:other_coach)
    assert_response :not_found
  end

  test "a file of another kind, and uploads with no bucket, are refused" do
    start("notes.docx", "application/msword")
    assert_equal [ 422, "file_type", "Pick a JPG or PNG photo, or a PDF." ],
                 [ response.status, *response.parsed_body["error"].values_at("code", "message") ]
    MediaStore.current = nil
    start("a.pdf", "application/pdf")
    assert_equal [ 503, "media_unavailable" ], [ response.status, response.parsed_body.dig("error", "code") ]
    assert_equal 0, DisagreementFile.count
  ensure
    MediaStore.current = MediaStore::Fake.new
  end

  def start(name, content_type)
    travel_to(t("2026-12-12 12:35")) do
      post "#{path}/disagreement/files", params: { name: name, content_type: content_type, byte_size: 2_000 }, headers: auth(:daniel), as: :json
    end
  end

  # Asks where to send the file and "sends" it; its id.
  def upload(store, name, content_type)
    start(name, content_type)
    assert_response :created
    id = response.parsed_body.fetch("id")
    store.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: content_type)
    id
  end

  test "nothing typed is refused, and another coach can't write" do
    send_text(" ")
    assert_response :unprocessable_entity
    assert_equal "disagree_text", response.parsed_body.dig("error", "code")
    send_text("Hello.", as: :other_coach)
    assert_response :not_found
    assert_equal 0, Disagreement.count
  end

  test "words that aren't text are refused as nothing typed, and a NUL is dropped" do
    send_text({ "a" => 1 })
    assert_response :unprocessable_entity
    assert_equal "disagree_text", response.parsed_body.dig("error", "code")
    send_text([ "x" ])
    assert_response :unprocessable_entity
    assert_equal 0, Disagreement.count

    send_text("We played\u0000 until 12:30.")
    assert_response :ok
    assert_equal "We played until 12:30.", lesson.reload.disagreement.reason
  end
end
