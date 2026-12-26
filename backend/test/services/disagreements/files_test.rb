require "test_helper"

# The photos and PDFs Lisa and Daniel add to a disagreement about Chloe's lesson, Sat 12 Dec, 11:00 am
# to 12:00 pm (spec, "Weather reports, coach no-show and contests", Joshua, 11 Dec 2026).
class DisagreementFilesTest < ActiveSupport::TestCase
  AFTER = "2026-12-12 12:30".freeze

  setup { @store = MediaStore.current = MediaStore::Fake.new }
  teardown { MediaStore.current = MediaStore::Fake.new }

  def lesson = lessons(:chloe_today)
  def person(side) = side == "coach" ? users(:daniel) : users(:lisa)
  def files(side, at: AFTER) = Disagreements::Files.new(lesson.reload, user: person(side), side: side, now: t(at))
  def start(side, name: "IMG_1.jpg", type: "image/jpeg", size: 2_000, at: AFTER) = files(side, at: at).start!(name: name, content_type: type, byte_size: size)
  def refusal(&) = assert_raises(Requests::Refused, &).code
  def page(side) = Disagreements::Page.new(lesson.reload, side: side, viewer: person(side), now: t(AFTER))
  def labels(side) = page(side).messages.map { |message| message.files.map { _1[:label] } }

  # Sent to the bucket; its id.
  def upload(side, **options)
    ticket = start(side, **options)
    @store.put(DisagreementFile.find(ticket[:id]).key, byte_size: 2_000, content_type: options.fetch(:type, "image/jpeg"))
    ticket[:id]
  end

  def write(side, *ids, at: AFTER)
    travel_to(t(at)) { Disagreements::Write.new(lesson.reload, user: person(side), side: side, text: "Daniel left at 11:30.", file_ids: ids, now: t(at)).call }
  end

  def decide(disagreement)
    disagreement.update!(outcome: "unchanged", decision: "It stays.", decided_at: t("2026-12-13 10:00"), decided_by: users(:lisa))
  end

  test "an upload link is for that file, and nobody sees the file until it is sent" do
    ticket = start("student", name: "C:\\fakepath\\booking.pdf", type: "application/pdf")
    file = DisagreementFile.find(ticket[:id])
    assert_equal [ "booking.pdf", "student", users(:lisa), nil ], [ file.name, file.side, file.uploaded_by, file.disagreement ]
    assert_match %r{\Adisagreements/#{lesson.id}/\h{8}-.*\.pdf\z}, file.key
    assert_equal({ "Content-Type" => "application/pdf", "x-goog-content-length-range" => "0,10485760", "x-goog-if-generation-match" => "0" }, ticket[:headers])
    write("student")
    assert_equal [ [] ], labels("coach")
  end

  test "Lisa's files go with her words, and Daniel's with his" do
    write("student", upload("student"), upload("student", name: "booking.pdf", type: "application/pdf"), upload("student", type: "image/png"))
    write("coach", upload("coach"))
    assert_equal [ [ "Photo 1", "booking.pdf", "Photo 2" ], [ "Photo 1" ] ], labels("coach")
    assert_equal labels("coach"), labels("student")
  end

  test "more can be added until HiCoach decides, and the other side is told" do
    disagreement = write("student")
    added = upload("student", at: "2026-12-16 09:00")
    files("student", at: "2026-12-16 09:01").add!([ added ])
    assert_equal [ [ "Photo 1" ] ], labels("coach")
    assert_equal [ [ users(:daniel), { "by" => "Lisa Moh" } ] ],
                 Notification.where(kind: "lesson_disagreement_files_added").map { [ _1.user, _1.data ] }
    assert_equal 4, page("student").files_form[:left]

    late = upload("student")
    decide(disagreement)
    assert_equal("cant_add_files", refusal { files("student").add!([ late ]) })
    assert_equal("cant_add_files", refusal { start("student") })
    assert_nil page("student").files_form
    assert_equal [ "Photo 1" ], labels("coach").first
  end

  test "a side that hasn't written adds files with its words, not before" do
    write("student")
    assert_equal("cant_add_files", refusal { files("coach").add!([ upload("coach") ]) })
  end

  test "not before the lesson ends, or after the 48 hours" do
    [ "2026-12-12 11:59", "2026-12-14 12:00" ].each { |at| assert_equal("cant_add_files", refusal { start("student", at: at) }) }
  end

  test "five files each side" do
    ids = Array.new(6) { upload("student") }
    assert_equal("file_count", refusal { write("student", *ids) })
    assert_equal 0, Disagreement.count
    write("student", *ids.first(4))
    assert_equal("file_count", refusal { files("student").add!(ids.last(2)) })
    assert_equal 4, labels("student").first.size
    files("student").add!([ ids[4] ])
    assert_equal("file_count", refusal { start("student") })
    assert_nil page("student").files_form
    write("coach", upload("coach"))
  end

  test "at most ten upload links in a day, for each person, and the refusal says so" do
    10.times { start("student") }
    refused = assert_raises(Requests::Refused) { start("student") }
    assert_equal [ "file_count", "You've tried 10 times, the most in a day. Try again tomorrow, or email the file to hello@hicoach.app." ],
                 [ refused.code, refused.message ]
    start("coach")
    assert_equal 11, DisagreementFile.count
    DisagreementFile.update_all(created_at: t(AFTER) - 1.day - 1.minute)
    start("student")
  end

  test "only JPG, PNG and PDF, up to 10 MB" do
    assert_equal %w[file_type file_size file_size file_size],
                 [ { type: "image/heic" }, { size: 10.megabytes + 1 }, { size: 0 }, { size: "big" } ].map { |options| refusal { start("student", **options) } }
    start("student", size: 10.megabytes)
  end

  test "a file that didn't arrive, isn't what it said, or is someone else's stops the words too" do
    missing = start("student")[:id]
    assert_equal("media_missing", refusal { write("student", missing) })
    swapped = start("student")[:id]
    @store.put(DisagreementFile.find(swapped).key, byte_size: 2_000, content_type: "text/html")
    assert_equal("file_type", refusal { write("student", swapped) })
    page = start("student")[:id]
    @store.put(DisagreementFile.find(page).key, byte_size: 2_000, content_type: "image/jpeg", start: "<html>".b)
    assert_equal("file_type", refusal { write("student", page) })
    assert_equal("media_missing", refusal { write("student", upload("coach")) })
    assert_equal("media_missing", refusal { write("student", "nonsense") })
    assert_equal 0, Disagreement.count
  end

  test "a link to a file works for 5 minutes" do
    file = DisagreementFile.find(upload("student"))
    assert_equal "https://storage.example.test/#{file.key}?expires_in=300", Disagreements::Files.link!(file)
  end

  test "files are deleted 2 years after they were sent, and unsent ones after a day" do
    sent, unsent = upload("student"), upload("student")
    write("student", sent)
    DisagreementFile.update_all(created_at: t(AFTER))
    keys = [ unsent, sent ].map { DisagreementFile.find(_1).key }
    clear = ->(at) { travel_to(t(at)) { ClearDisagreementFilesJob.perform_now } }

    clear.("2026-12-13 12:29")
    assert_equal 2, DisagreementFile.count
    clear.("2026-12-13 12:31")
    assert_equal [ [ sent ], keys.first(1) ], [ DisagreementFile.ids, @store.deleted ]
    clear.("2028-12-12 12:29")
    assert_equal [ sent ], DisagreementFile.ids
    clear.("2028-12-12 12:31")
    assert_equal [ [], keys ], [ DisagreementFile.ids, @store.deleted ]
    # The security log's line of each run (Disposal); the lines of the first runs are over a year old by the last.
    assert_equal [ 0, 1 ], Disposal.where(kind: "disagreement_files").order(:created_at).pluck(:deleted)
    assert_equal [ "Daniel left at 11:30." ], page("coach").messages.map(&:text)
  end

  test "a file the bucket can't delete now is tried again" do
    unsent = upload("student")
    DisagreementFile.update_all(created_at: t("2026-12-01 09:00"))
    down = ->(_key) { raise MediaStore::Unavailable, "down" }
    @store.stub(:delete, down) { Disagreements::Files.clear_old!(now: t(AFTER), store: @store) }
    assert_equal [ unsent ], DisagreementFile.ids
  end
end
