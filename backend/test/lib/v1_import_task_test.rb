require "test_helper"
require "rake"
require "support/v1_database"

class V1ImportTaskTest < ActiveSupport::TestCase
  include V1Database::Connected

  # The last two are never set where these tests run; they are cleared so a stray one can't decide a test.
  KEYS = %w[V1_DATABASE_URL V1_CARDS_LIST V1_FILES_DIR V1_STATEMENTS_DIR WRITE V1_TEST_ACCOUNTS HICOACH_REHEARSAL_DATABASE V1_KEEP_EMAILS AIRWALLEX_LIVE HICOACH_STAGING].freeze

  setup do
    travel_to Time.utc(2027, 3, 1, 4)   # the sample copy of v1 has lessons still to come on this day
    Rails.application.load_tasks unless Rake::Task.task_defined?("v1:import")
    %w[v1:import v1:cards v1:cards_lookup v1:files v1:credit_left v1:coach_statements].each { Rake::Task[_1].reenable }
    @saved = KEYS.to_h { [ _1, ENV[_1] ] }
  end

  teardown { @saved.each { |key, value| ENV[key] = value } }

  def run_task(task = "v1:import", **env)
    KEYS.each { ENV[_1] = nil }
    env.each { |key, value| ENV[key.to_s] = value }
    capture_io { Rake::Task[task].invoke }.first
  end

  test "it needs the address of the copy of v1" do
    error = assert_raises(SystemExit) { run_task }
    assert_match "V1_DATABASE_URL", error.message
  end

  test "without WRITE=1 it is a dry run: it prints the counts and writes nothing" do
    users = User.count

    output = run_task(V1_DATABASE_URL: V1Database.url)

    assert_match "dry run. Nothing was written", output
    newest = [ "SELECT max(updated_at) AS at FROM bookings", "SELECT max(created_at) AS at FROM messages" ].map { Import::V1::Source.rows(_1).first["at"] }.max
    assert_match "The last booking or message in this copy of v1: #{Copy.day_time(newest.in_time_zone)} #{newest.in_time_zone.year}.", output
    assert_match(/The four numbers in this copy of v1.*newest booking made: .*newest message: .*people: 19, or 20 .*bookings: 53, or 54 /m, output)
    assert_match "users: 20 in v1, 9 would be written to v2, 1 joined to a row v2 already has, 10 left out", output
    assert_match "left out, closed_in_v1: 1", output
    assert_equal users, User.count
    assert_not V1Import.exists?
  end

  test "with WRITE=1 it writes, leaves out the made-up accounts it is told of, and refuses a second run" do
    output = run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1", V1_TEST_ACCOUNTS: " Tom@OldApp.example ,")

    assert_match "users: 20 in v1, 8 written to v2, 1 joined to a row v2 already has, 11 left out", output
    assert_match "left out, test_account: 2", output
    assert_no_match(/scrub/, output)
    assert_equal "lisa.moh@oldapp.example", moved(:lisa).email

    Rake::Task["v1:import"].reenable
    error = assert_raises(SystemExit) { run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1") }
    assert_match "already holds an import", error.message
  end

  test "a written import leaves Postgres with a true count of what it wrote, so that the check after it is quick" do
    counted = -> { ApplicationRecord.connection.select_value("SELECT reltuples FROM pg_class WHERE oid = 'v1_imports'::regclass").to_i }
    ApplicationRecord.connection.execute("ANALYZE v1_imports")
    assert_equal 0, counted.call

    asked = []
    ActiveSupport::Notifications.subscribed(->(event) { asked << event.payload[:sql] }, "sql.active_record") { run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1") }

    # Only HiCoach's own tables: for Postgres's own, the live login is told "permission denied" eleven times.
    assert_match(/\AANALYZE "\w+", .*"v1_imports"/, asked.grep(/\AANALYZE/).sole)
    assert_operator V1Import.count, :>, 0
    assert_equal V1Import.count, counted.call
  end

  test "on the rehearsal site the same run replaces every contact but the keep list's, and prints counts" do
    output = run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1", V1_KEEP_EMAILS: "Lisa.Moh@oldapp.example",
                      HICOACH_REHEARSAL_DATABASE: ApplicationRecord.connection.current_database)

    assert_match "contact scrub: every email and phone number not on the keep list was replaced or blanked.", output
    assert_match(/users\.email: \d+ changed, 1 kept/, output)
    assert_match "keep list: 1 given, 1 found among the logins", output
    assert_no_match(/oldapp|example\.sg/i, output)
    assert_equal [ "lisa.moh@oldapp.example" ], User.where.not("email LIKE '%@rehearsal.invalid'").pluck(:email)
    # Only the kept login keeps a number: the one Lisa brought from v1.
    assert_equal [ "lisa.moh@oldapp.example" ], User.where.not(whatsapp_number: nil).pluck(:email)
  end

  test "a rehearsal setting that names another database stops the run before anything is written" do
    error = assert_raises(SystemExit) do
      run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1", HICOACH_REHEARSAL_DATABASE: "hicoach_production")
    end

    assert_match "names another database", error.message
    assert_not V1Import.exists?
    assert_empty User.where("email LIKE '%.invalid'")
  end

  test "a keep list where nothing says rehearsal stops the run: no scrub would happen" do
    error = assert_raises(SystemExit) { run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1", V1_KEEP_EMAILS: "lisa.moh@oldapp.example") }

    assert_match "HICOACH_REHEARSAL_DATABASE is not", error.message
    assert_not V1Import.exists?
  end

  test "fill_forward is a dry run without WRITE=1, and writes with it" do
    Rake::Task["v1:fill_forward"].reenable
    run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1")
    lessons = Lesson.count

    ENV["WRITE"] = nil
    output = capture_io { Rake::Task["v1:fill_forward"].invoke }.first
    assert_match "dry run. Nothing was written", output
    assert_equal lessons, Lesson.count

    Rake::Task["v1:fill_forward"].reenable
    ENV["WRITE"] = "1"
    assert_match "written to v2", capture_io { Rake::Task["v1:fill_forward"].invoke }.first
  end

  test "check prints the numbers, writes nothing and ends with an error while one fails" do
    run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1")
    Rake::Task["v1:check"].reenable
    lessons = Lesson.count

    output = capture_io { assert_raises(SystemExit) { Rake::Task["v1:check"].invoke } }.first

    assert_match "v1 import check", output
    assert_match "NO-GO", output
    assert_equal lessons, Lesson.count
  end

  test "the saved cards are read from the file it is given, as a dry run unless WRITE=1" do
    error = assert_raises(SystemExit) { run_task("v1:cards", V1_DATABASE_URL: V1Database.url) }
    assert_match "V1_CARDS_LIST", error.message

    Import::V1::Source.connect!(V1Database.config)
    Import::V1::Run.call(write: true)
    Tempfile.create("list") do |file|
      file.write("Airwallex consent ID,Airwallex customer ID,Airwallex payment method ID,External Card ID,External customer ID," \
                 "Migration failure reason,Is verified,Card issuing country\ncst_made0up0one,cus_made0up0one,mtd_made0up0one,pm_lisa,cus_lisa,NULL,TRUE,SG\n")
      file.flush
      Rake::Task["v1:cards"].reenable
      error = assert_raises(SystemExit) { run_task("v1:cards", V1_DATABASE_URL: V1Database.url, V1_CARDS_LIST: file.path, WRITE: "1") }
      assert_match "no Airwallex keys", error.message
      with_payments do |fake|
        fake.consent_becomes("cst_made0up0one", "VERIFIED", customer_id: "cus_made0up0one")
        { nil => [ "1 would be written to v2", 0 ], "1" => [ "1 written to v2", 1 ] }.each do |write, (words, cards)|
          Rake::Task["v1:cards"].reenable
          assert_match words, run_task("v1:cards", V1_DATABASE_URL: V1Database.url, V1_CARDS_LIST: file.path, WRITE: write)
          assert_equal cards, moved(:lisa).payment_cards.count
        end
      end

      error = assert_raises(SystemExit) { run_task("v1:cards_lookup", V1_CARDS_LIST: file.path) }
      assert_match "no Airwallex keys", error.message
      Rake::Task["v1:cards_lookup"].reenable
      with_payments { assert_match "rows in the list: 1.", run_task("v1:cards_lookup", V1_CARDS_LIST: file.path) }
    end
  end

  test "the photos: without a folder it names the files to copy, with one it is a dry run unless WRITE=1" do
    Import::V1::Run.call(write: true)
    names = run_task("v1:files", V1_DATABASE_URL: V1Database.url)
    assert_match "Files to copy from v1's storage: 8. Nothing was written.", names
    assert_includes names.lines(chomp: true), "file: #{V1Files.key(:maya)}"

    store = MediaStore.current
    MediaStore.current = MediaStore::Fake.new
    V1Files.folder do |folder|
      { nil => [ "3 would be written to v2", false ], "1" => [ "3 written to v2", true ] }.each do |write, (words, there)|
        Rake::Task["v1:files"].reenable
        assert_match words, run_task("v1:files", V1_DATABASE_URL: V1Database.url, V1_FILES_DIR: folder, WRITE: write)
        Import::V1::Source.connect!(V1Database.config)
        assert_equal there, moved(:maya).coach_profile.photo_key.present?
      end
    end
  ensure
    MediaStore.current = store if store
  end

  test "v1:credit_left lists each balance that stayed behind by ids, the most first, and names nobody" do
    error = assert_raises(SystemExit) { run_task("v1:credit_left", V1_DATABASE_URL: V1Database.url) }
    assert_match "nothing to list", error.message

    run_task(V1_DATABASE_URL: V1Database.url, WRITE: "1")
    Rake::Task["v1:credit_left"].reenable
    before = [ V1Import.count, CreditBatch.count ]
    output = run_task("v1:credit_left", V1_DATABASE_URL: V1Database.url)

    login = Learner.find(V1Import.find_by!(v1_table: "students", v1_id: V1Database.id("student-priya")).v2_id).user_id
    priya = "v2 login #{login}, v1 student #{V1Database.id("student-priya")}, v1 coach #{V1Database.id("coach-daniel")}"
    lines = output.lines(chomp: true)
    assert_includes lines, "3 h, expired_in_v1: #{priya}"
    assert_includes lines, "2 h, no_expiry_date: #{priya}"
    assert_operator lines.index { _1.start_with?("3 h") }, :<, lines.index { _1.start_with?("2 h") }
    assert_includes lines, "Taken in v1 for lessons it hasn't finished, which didn't move: 1."
    assert_equal "1 h of credit, credit_lesson_with_no_usable_wallet: #{priya}, v1 booking #{V1Database.id("booking-priya_credit")}", lines.last
    assert_no_match(/no_credit_left/, output)
    User.pluck(:name, :email).flatten.compact.each { assert_not_includes output, _1 }
    assert_equal before, [ V1Import.count, CreditBatch.count ]
  end

  test "v1:coach_statements that can't write a file never prints its name, which is a coach's address" do
    refuse = ->(*, **) { raise Errno::EACCES, "/v1-statements/daniel@example.com 1234.pdf" }
    printed = nil
    Dir.mktmpdir do |folder|
      Import::V1::CoachStatements.stub(:call, refuse) do
        printed = assert_raises(SystemExit) { run_task("v1:coach_statements", V1_DATABASE_URL: V1Database.url, V1_STATEMENTS_DIR: folder) }.message
      end
    end
    assert_equal "A statement couldn't be written to the folder (EACCES). Some may be there. Run it again.", printed
  end

  test "v1:coach_statements needs no import, prints counts only, and won't write into the code's own folder, which is public" do
    output = run_task("v1:coach_statements", V1_DATABASE_URL: V1Database.url)
    assert_includes output, "Nothing was written."
    assert_no_match(/@|Daniel|Reyes/, output)

    { Rails.root.join("tmp").to_s => "inside the code's own folder", "/no/such/folder" => "There is no folder" }.each do |folder, words|
      Rake::Task["v1:coach_statements"].reenable
      error = assert_raises(SystemExit) { run_task("v1:coach_statements", V1_DATABASE_URL: V1Database.url, V1_STATEMENTS_DIR: folder) }
      assert_match words, error.message
    end
  end
end
