require "test_helper"

# Lisa disagrees about Chloe's lesson, today 11:00 am to 12:00 pm, in a browser,
# hicoach.app/home/lessons/<id>/disagree, or answers Daniel (spec, "Weather reports, coach no-show
# and contests", Joshua, 11 Dec 2026).
class WebDisagreementPagesTest < ActionDispatch::IntegrationTest
  def lesson = lessons(:chloe_today)
  def lesson_path = "/home/lessons/#{lesson.id}"
  def link = %(href="#{lesson_path}/disagree">)

  def as_lisa(at, &)
    travel_to(t(at)) do
      post "/auth/password", params: { email: users(:lisa).email, password: "correct-horse", return_to: "/home" }
      yield
    end
  end

  def page_text = CGI.unescapeHTML(response.body)

  test "before the lesson ends, and after the 48 hours, there is no button" do
    [ "2026-12-12 11:59", "2026-12-14 12:00" ].each do |at|
      as_lisa(at) do
        get lesson_path
        assert_not_includes response.body, link
        get "#{lesson_path}/disagree"
        assert_redirected_to lesson_path
      end
    end
  end

  test "Lisa says why, and the lesson's page then shows it" do
    as_lisa("2026-12-12 12:30") do
      get lesson_path
      assert_includes response.body, "#{link}Report"
      get "#{lesson_path}/disagree"
      assert_response :ok
      assert_includes page_text, "Daniel sees what you write and can answer. HiCoach then decides, and you're both told."

      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.\n<b>Really</b>" }
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes page_text, "Sent. Daniel is told, and HiCoach looks into it."
      assert_includes page_text, "Daniel is told and can send their side. Then HiCoach decides."
      assert_includes response.body, "Daniel left at 11:30.\n&lt;b&gt;Really&lt;/b&gt;"
      assert_not_includes response.body, link
    end
  end

  # The file picker is an unseen input laid over "Add photos or PDFs". Without its label holding it, it
  # covered the whole page: tapping Send, or the box to type in, opened the phone's files (23 Dec 2026).
  test "the unseen file picker stays inside its own button" do
    styles = Rails.root.join("app/assets/stylesheets/web.css").read
    assert_match(/^\.web-files-add input \{ position: absolute;/, styles)
    assert_match(/^\.web-files-add \{[^}]*position: relative;/, styles)
  end

  # Asks where to send the file, as the page's script does, and "sends" it; its id.
  def upload(name, content_type)
    post "#{lesson_path}/disagree/files", params: { name: name, content_type: content_type, byte_size: 2_000 }, as: :json
    assert_response :created
    id = response.parsed_body.fetch("id")
    MediaStore.current.put(DisagreementFile.find(id).key, byte_size: 2_000, content_type: content_type)
    id
  end

  test "Lisa sends a photo with her words, adds a PDF later, and opens them" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      get "#{lesson_path}/disagree"
      assert_includes page_text, "Up to 5 files, 10 MB each. Daniel can open them. Once sent, you can't take them back."
      photo = upload("IMG_1.jpg", "image/jpeg")
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.", file_ids: [ photo ] }
      follow_redirect!
      assert_includes response.body, %(href="#{lesson_path}/disagree/files/#{photo}" target="_blank" rel="noopener">Photo 1</a>)
      assert_includes response.body, %(href="#{lesson_path}/disagree/files">Add photos or PDFs)

      get "#{lesson_path}/disagree/files"
      assert_includes page_text, "You can add 4 more, 10 MB each."
      assert_not_includes page_text, "You can add more until HiCoach decides."
      put "#{lesson_path}/disagree/files", params: { file_ids: [ upload("court-booking.pdf", "application/pdf") ] }
      assert_redirected_to lesson_path
      follow_redirect!
      assert_includes page_text, "Added. Daniel is told."
      assert_includes page_text, "court-booking.pdf"

      get "#{lesson_path}/disagree/files/#{photo}"
      assert_redirected_to "https://storage.example.test/#{DisagreementFile.find(photo).key}?expires_in=300"
    end
  end

  test "words that can't be sent keep the files that arrived" do
    as_lisa("2026-12-12 12:30") do
      id = upload("court-booking.pdf", "application/pdf")
      post "#{lesson_path}/disagree", params: { text: " ", file_ids: [ id ] }
      assert_response :unprocessable_entity
      assert_includes response.body, %(name="file_ids[]" value="#{id}")
      assert_includes response.body, "court-booking.pdf"
    end
  end

  test "a file that can't be taken says why, and there is no page for adding before she has written" do
    as_lisa("2026-12-12 12:30") do
      post "#{lesson_path}/disagree/files", params: { name: "a.docx", content_type: "application/msword", byte_size: 10 }, as: :json
      assert_equal [ 422, "Pick a JPG or PNG photo, or a PDF." ], [ response.status, response.parsed_body["error"] ]
      get "#{lesson_path}/disagree/files"
      assert_redirected_to lesson_path
    end
  end

  test "someone else can't open a file" do
    id = nil
    as_lisa("2026-12-12 12:30") do
      id = upload("court-booking.pdf", "application/pdf")
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.", file_ids: [ id ] }
    end
    delete "/auth"
    get "#{lesson_path}/disagree/files/#{id}"
    assert_redirected_to student_home_page_path(return_to: request.path)
  end

  test "NUL characters are taken out of the words, as in the app" do
    as_lisa("2026-12-12 12:30") { post "#{lesson_path}/disagree", params: { text: "Daniel left \u0000at 11:30." } }
    assert_redirected_to lesson_path
    assert_equal "Daniel left at 11:30.", lesson.disagreement.reason
  end

  test "nothing typed keeps the form open and says so" do
    as_lisa("2026-12-12 12:30") { post "#{lesson_path}/disagree", params: { text: " " } }
    assert_response :unprocessable_entity
    assert_select "#disagree-error[role=alert]", "Say what happened, in up to 1,000 characters."
    assert_select "textarea[name=text][aria-invalid=true][aria-describedby=disagree-error]"
    assert_includes response.body, "shown.focus()"
  end

  test "when Daniel disagrees her home asks for her side, and she sends it" do
    travel_to(t("2026-12-12 12:30")) { Disagreements::Write.new(lesson, user: users(:daniel), side: "coach", text: "We played until 12:30.", now: Time.current).call }
    as_lisa("2026-12-13 09:00") do
      get "/home"
      assert_includes page_text, "Daniel disagrees. Send your side."
      assert_includes response.body, %(href="#{lesson_path}")
      get lesson_path
      assert_includes response.body, "#{link}Send your side"
      get "#{lesson_path}/disagree"
      assert_includes page_text, "Daniel wrote"
      assert_includes page_text, "We played until 12:30."

      post "#{lesson_path}/disagree", params: { text: "We stopped at 12." }
      get "/home"
      assert_not_includes page_text, "Daniel disagrees."
    end
    assert_equal "We stopped at 12.", lesson.disagreement.reload.reply
  end

  test "someone else's lesson is not found" do
    other = Lesson.where.not(payer: users(:lisa)).where.not(learner: learners(:chloe)).first
    as_lisa("2026-12-12 12:30") do
      post "/home/lessons/#{other.id}/disagree", params: { text: "Hello." }
      assert_response :not_found
    end
  end

  # A browser counts a line break as one character against the box's 1,000 (maxlength) and sends it as two.
  test "1,000 characters with line breaks, as the box lets her type them, are sent" do
    as_lisa("2026-12-12 12:30") { post "#{lesson_path}/disagree", params: { text: Array.new(10) { "x" * 99 }.join("\r\n") } }
    assert_redirected_to lesson_path, css_select("#disagree-error").text
  end

  test "files added to words already sent are still listed when the bucket can't be reached at that moment" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30." }
      id = upload("court-booking.pdf", "application/pdf")
      MediaStore.current.stub(:info, ->(*) { raise MediaStore::Unavailable }) { put "#{lesson_path}/disagree/files", params: { file_ids: [ id ] } }
      follow_redirect! if response.redirect?
      assert_select ".web-error", Copy.refusal("media_unavailable")
      assert_select "input[name='file_ids[]'][value='#{id}']", 1
    end
  end

  test "files added to words already sent, one of them not hers: refused with the reason, and only her own is still listed" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30." }
      own = upload("court-booking.pdf", "application/pdf")
      put "#{lesson_path}/disagree/files", params: { file_ids: [ own, SecureRandom.uuid ] }
      assert_response :unprocessable_entity
      assert_select ".web-error", Copy.refusal("media_missing")
      assert_equal [ own ], css_select("input[name='file_ids[]']").map { _1["value"] }
      assert_empty lesson.disagreement.files
    end
  end

  test "the bucket can't be reached as she sends: her words and the file that arrived stay in the form, and no other file" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      sent, taken_out = upload("court-booking.pdf", "application/pdf"), upload("chat.pdf", "application/pdf")
      MediaStore.current.stub(:info, ->(*) { raise MediaStore::Unavailable }) do
        post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.", file_ids: [ sent ] }
      end
      assert_response :unprocessable_entity
      assert_select "#disagree-error", Copy.refusal("media_unavailable")
      assert_select "textarea[name=text]", "Daniel left at 11:30."
      assert_equal [ sent ], css_select("input[name='file_ids[]']").map { _1["value"] }
      assert_nil lesson.disagreement

      # Asked for again on the open form, the same words and file go.
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.", file_ids: [ sent ] }
      assert_redirected_to lesson_path
      assert_equal [ sent ], lesson.reload_disagreement.files.ids
      assert_nil DisagreementFile.find(taken_out).disagreement_id
    end
  end

  test "words sent after the 48 hours go back to the lesson, which says why" do
    as_lisa("2026-12-14 12:00") do
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30." }
      assert_redirected_to lesson_path
      follow_redirect!
      assert_select ".web-error", Copy.refusal("cant_disagree")
    end
    assert_nil lesson.disagreement
  end

  test "no upload while the bucket can't be reached: the page's script is told in words" do
    as_lisa("2026-12-12 12:30") do
      MediaStore.current.stub(:upload, ->(*, **) { raise MediaStore::Unavailable }) do
        post "#{lesson_path}/disagree/files", params: { name: "a.pdf", content_type: "application/pdf", byte_size: 10 }, as: :json
      end
      assert_response :service_unavailable
      assert_equal Copy.refusal("media_unavailable"), response.parsed_body["error"]
    end
  end

  test "with 5 files sent there is no page to add more, and one added all the same is refused with the reason" do
    MediaStore.current = MediaStore::Fake.new
    as_lisa("2026-12-12 12:30") do
      post "#{lesson_path}/disagree", params: { text: "Daniel left at 11:30.", file_ids: Array.new(4) { upload("#{_1}.pdf", "application/pdf") } }
      get "#{lesson_path}/disagree/files"
      assert_includes page_text, "You can add 1 more, 10 MB each."
      assert_select "#files[data-left='1'][data-needed=true]"
      last, late = upload("last.pdf", "application/pdf"), upload("late.pdf", "application/pdf")
      put "#{lesson_path}/disagree/files", params: { file_ids: [ last ] }
      get "#{lesson_path}/disagree/files"
      assert_redirected_to lesson_path
      put "#{lesson_path}/disagree/files", params: { file_ids: [ late ] }
      follow_redirect!
      assert_select ".web-error", Copy.refusal("file_count")
      assert_equal 5, lesson.disagreement.files.count
    end
  end
end
