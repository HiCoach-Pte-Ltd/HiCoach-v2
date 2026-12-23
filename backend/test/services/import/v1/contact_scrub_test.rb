require "test_helper"
require "support/v1_database"

# The rehearsal's contact scrub, on the made-up v1 people and v2's own test people. Nobody here is real.
class Import::V1::ContactScrubTest < ActiveSupport::TestCase
  include V1Database::Connected
  include ActiveJob::TestHelper

  Scrub = Import::V1::ContactScrub
  Run = Import::V1::Run
  MADE_UP = /\A[a-z]+-\h{8}(-\h{4}){3}-\h{12}@rehearsal\.invalid\z/

  # One row of every kind of contact v2 can hold, beside the fixtures' logins, calendars and bank account.
  setup do
    @staff = StaffMember.create!(email: "hana@hicoach.app", user: users(:sarah_chen))
    EmailCode.create!(purpose: "password_reset", email: "lisa.moh@example.sg", code_digest: "made-up", expires_at: 1.hour.from_now)
    InvitedStudent.create!(coach_profile: coach_profiles(:daniel), name: "Wei Chua", mobile: "91230010")
    give_card(users(:lisa), payment_method_id: "pm_made_up")
    calendar_connections(:daniel).update!(access_token: "made-up-access", refresh_token: "made-up-refresh",
                                          hicoach_calendar_id: "made-up@group.calendar.google.example",
                                          calendars: [ { "id" => "daniel.reyes@gmail.example", "name" => "Daniel", "main" => true } ],
                                          blocking_ids: [ "daniel.reyes@gmail.example" ])
    Payout.create!(withdrawal: withdrawals(:daniel_last_sunday), staff: users(:sarah_chen), amount_cents: 503_456,
                   recipient_id: "ben_fixture_daniel", bank: "dbs", last4: "4321", request_id: "made-up-request")
    sign_in = users(:lisa).allowlisted_jwts.create!(jti: "made-up-jti", exp: 30.days.from_now)
    PushDevices.record(sign_in, token: "made-up-push-token", platform: "android", allows_notifications: true,
                                allows_alarm: false, app_version: "2.0.0")
  end

  def database = ApplicationRecord.connection.current_database

  # What the rehearsal site's environment holds, with a keep list when one is given.
  def rehearsal(keep: nil, **more) = { Scrub::SITE => database, Scrub::KEEP => keep }.merge(more.stringify_keys).compact

  def scrub(...) = Scrub.new(env: rehearsal(...))

  def import(...) = Run.call(write: true, scrub: scrub(...))

  def addresses = User.pluck(:email) + StaffMember.pluck(:email) + EmailCode.pluck(:email) + CalendarConnection.pluck(:google_account)

  # Everything the scrub could change, and whether an import was written.
  def contacts
    [ User.order(:id).pluck(:id, :email, :name, :whatsapp_number, :airwallex_customer_id), StaffMember.order(:id).pluck(:email),
      EmailCode.pluck(:email), InvitedStudent.pluck(:mobile), PaymentCard.pluck(:consent_id, :payment_method_id),
      CalendarConnection.order(:id).map { [ _1.google_account, _1.access_token, _1.refresh_token, _1.hicoach_calendar_id, _1.calendars, _1.blocking_ids ] },
      CoachBankAccount.pluck(:recipient_id), Payout.pluck(:recipient_id), PushDevice.pluck(:token), V1Import.count ]
  end

  test "an import on the rehearsal leaves every email a made-up one that ends .invalid, each different" do
    real = addresses

    import

    assert_equal real.size + 9, addresses.size
    assert_empty addresses.grep_v(MADE_UP)
    assert_equal addresses.uniq, addresses
    assert_empty addresses & real
  end

  test "every phone number is blanked" do
    assert_operator User.where.not(whatsapp_number: nil).count, :>=, 9

    import

    assert_empty User.where.not(whatsapp_number: nil)
    assert_equal [ "" ], InvitedStudent.pluck(:mobile)
  end

  test "what a card is charged with, where a payout goes, how a calendar is opened and a phone's push token are replaced too" do
    import

    lisa = users(:lisa).reload
    assert_nil lisa.airwallex_customer_id
    assert_equal [ [ "scrubbed-#{lisa.payment_cards.sole.id}", nil ] ], PaymentCard.pluck(:consent_id, :payment_method_id)
    assert_equal "scrubbed-#{coach_bank_accounts(:daniel).id}", coach_bank_accounts(:daniel).reload.recipient_id
    assert_equal [ "scrubbed-#{Payout.sole.id}" ], Payout.pluck(:recipient_id)
    assert_equal [ "scrubbed-#{PushDevice.sole.id}" ], PushDevice.pluck(:token)

    calendar = calendar_connections(:daniel).reload
    assert_equal [ nil, nil, nil, [], [] ], [ calendar.access_token, calendar.refresh_token, calendar.hicoach_calendar_id, calendar.calendars, calendar.blocking_ids ]
    assert_empty CalendarConnection.readable
  end

  test "a login that was named after its email is named after its made-up one" do
    marcus = users(:marcus)
    marcus.update!(name: marcus.email.split("@").first)
    import

    assert_equal "user-#{marcus.id}", marcus.reload.name
    assert_equal "New student", moved(:tom).name
    assert_equal "Daniel Reyes", moved(:daniel).name
  end

  test "an address on the keep list is left as it is, whatever capitals the list has it in" do
    daniel = users(:daniel).attributes

    counts = import(keep: " Lisa.Moh@OLDAPP.example ,DANIEL@example.sg,hana@hicoach.app").contacts

    assert_equal "lisa.moh@oldapp.example", moved(:lisa).email
    assert_equal daniel, users(:daniel).reload.attributes
    assert_equal "hana@hicoach.app", @staff.reload.email
    assert_equal %w[daniel@example.sg hana@hicoach.app lisa.moh@oldapp.example], addresses.grep_v(MADE_UP).sort
    # Daniel's own number in v2, and the number Lisa brought from v1 (piece 4).
    assert_equal [ "+6591230001", "+6591234567" ], User.where.not(whatsapp_number: nil).pluck(:whatsapp_number).sort
    assert_equal 2, counts.columns["users.email"][:kept]
    assert_equal 1, counts.columns["staff_members.email"][:kept]
    assert_equal [ 3, 2 ], [ counts.keep_given, counts.keep_found ]
  end

  test "the keep list keeps a login and its number, not its card, its bank account or its calendar" do
    give_card(users(:daniel))

    import(keep: "daniel@example.sg")

    assert(PaymentCard.pluck(:consent_id).all? { _1.start_with?("scrubbed-") })
    assert coach_bank_accounts(:daniel).reload.recipient_id.start_with?("scrubbed-")
    assert_nil calendar_connections(:daniel).reload.refresh_token
  end

  test "once a database holds an import, the scrub alone is refused and changes nothing, as on the live v2 after cutover" do
    import(keep: "daniel@example.sg")
    users(:daniel).update_columns(email: "daniel.new@example.sg", whatsapp_number: "+6591234567")
    after_import = contacts

    alone = scrub
    error = assert_raises(Scrub::Refused) { alone.call }
    checked_first = scrub.tap(&:check_site!)
    again = assert_raises(Scrub::Refused) { checked_first.call }

    assert_match "only runs once, as the last step of an import", error.message
    assert_match "only runs once, as the last step of an import", again.message
    assert_equal after_import, contacts
  end

  test "the scrub an import used can't be run a second time" do
    used = scrub
    Run.call(write: true, scrub: used)
    users(:daniel).update_columns(email: "daniel.new@example.sg")
    after_import = contacts

    error = assert_raises(Scrub::Refused) { used.call }

    assert_match "only runs once", error.message
    assert_equal after_import, contacts
  end

  test "a dry run counts what the scrub would change, and changes nothing" do
    before = contacts

    dry = Run.call(scrub: scrub)
    assert_equal before, contacts
    assert_match "contact scrub: dry run. Nothing was changed.", dry.to_s

    assert_equal dry.contacts, import.contacts
  end

  test "a kept account signs in with its old address and password; a scrubbed one only with its made-up address" do
    import(keep: "lisa.moh@oldapp.example")

    assert_equal moved(:lisa), Identity::PasswordLogin.call(email: "Lisa.Moh@OldApp.example", password: V1Database::PASSWORD)
    assert_nil Identity::PasswordLogin.call(email: "lisa.moh@example.sg", password: "correct-horse")
    assert_equal users(:lisa), Identity::PasswordLogin.call(email: users(:lisa).reload.email, password: "correct-horse")
  end

  test "the import and the scrub are written together or not at all" do
    before = contacts
    failing = Class.new(Scrub) { def call = raise("the scrub failed") }.new(env: rehearsal)

    assert_raises(Run::Stopped) { Run.call(write: true, scrub: failing) }

    assert_equal before, contacts
  end

  test "a run that would leave a real address in place stops, and nothing is written" do
    ApplicationRecord.connection.execute(<<~SQL)
      CREATE FUNCTION keep_old_email() RETURNS trigger AS $$ BEGIN NEW.email := OLD.email; RETURN NEW; END $$ LANGUAGE plpgsql;
      CREATE TRIGGER keep_old_email BEFORE UPDATE ON users FOR EACH ROW WHEN (OLD.email = 'priya@example.sg') EXECUTE FUNCTION keep_old_email();
    SQL
    before = contacts

    error = assert_raises(Run::Stopped) { import }

    assert_match "ContactScrub::StillReal", error.message
    assert_no_match(/priya/, error.message)
    assert_equal before, contacts
  end

  test "a run that would leave a phone number in place stops, and nothing is written" do
    ApplicationRecord.connection.execute(<<~SQL)
      CREATE FUNCTION keep_old_number() RETURNS trigger AS $$ BEGIN NEW.whatsapp_number := OLD.whatsapp_number; RETURN NEW; END $$ LANGUAGE plpgsql;
      CREATE TRIGGER keep_old_number BEFORE UPDATE ON users FOR EACH ROW WHEN (OLD.whatsapp_number IS NOT NULL) EXECUTE FUNCTION keep_old_number();
    SQL
    users(:lisa).update_columns(whatsapp_number: "+6598765432")
    before = contacts

    error = assert_raises(Run::Stopped) { import }

    assert_match "ContactScrub::StillReal", error.message
    assert_no_match(/98765432/, error.message)
    assert_equal before, contacts
  end

  test "it queues no job and sends no mail" do
    assert_no_enqueued_jobs do
      assert_no_difference("ActionMailer::Base.deliveries.size") { import }
    end
  end

  test "the report and the SQL log hold columns and counts, never an address, a number or a full name" do
    details = addresses + User.pluck(:whatsapp_number) + User.pluck(:name).grep(/ /) + InvitedStudent.pluck(:name, :mobile).flatten
    details += V1Database::ROWS["users"].map { _1[:email].strip }
    details = details.compact_blank.map(&:downcase).uniq
    assert_operator details.size, :>=, 50

    log = StringIO.new
    kept, ActiveRecord::Base.logger = ActiveRecord::Base.logger, ActiveSupport::Logger.new(log, level: :debug)
    text = import(keep: "lisa.moh@oldapp.example,daniel@example.sg").to_s
    User.first # the log is back on afterwards
    ActiveRecord::Base.logger = kept

    details.each do |detail|
      assert_not_includes text.downcase, detail
      assert_not_includes log.string.downcase, detail
    end
    assert_match "contact scrub: every email and phone number not on the keep list was replaced or blanked.", text
    assert_match(/^  users\.email: \d+ changed, 2 kept$/, text)
    assert_match(/^  users\.whatsapp_number: \d+ changed$/, text)
    assert_match(/^  invited_students\.mobile: 1 changed$/, text)
    assert_match "  keep list: 2 given, 2 found among the logins", text
    assert_match(/"users"/, log.string)
  end

  # v2 has no address column that can be empty today. A rule must cope with one all the same.
  test "a row with no address at all is not taken for a kept one" do
    connection = ApplicationRecord.connection
    connection.execute(<<~SQL)
      CREATE TEMP TABLE probe (id uuid DEFAULT gen_random_uuid(), email text, phone text);
      INSERT INTO probe (email, phone) VALUES (NULL, '91230011'), ('kept@example.sg', '91230012'), ('other@example.sg', '91230013');
    SQL

    changed = connection.exec_update(Scrub.gone("probe", "phone", keep_by: "email").change, "Probe", [ "kept@example.sg" ])

    assert_equal 2, changed
    assert_equal [ "91230012" ], connection.select_values("SELECT phone FROM probe WHERE phone IS NOT NULL")
  end

  test "the keep list is sent beside the database's statements, never inside their text" do
    texts = []
    listener = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, payload| texts << payload[:sql] }

    import(keep: "Daniel@Example.sg")

    assert_equal 1, texts.grep(/\AUPDATE users SET email/).size
    assert_empty texts.grep(/daniel@example/i)
  ensure
    ActiveSupport::Notifications.unsubscribe(listener)
  end

  # ---- where it refuses ----

  # Refused before the import has read anything of v1, and with v2 as it was.
  def assert_refused(words, env)
    before = contacts
    reads = 0
    reading = Class.new { define_method(:call) { |_report| reads += 1 } }.new

    error = assert_raises(Scrub::Refused) { Run.call(write: true, steps: [ reading ], scrub: Scrub.new(env: env)) }

    assert_match words, error.message
    assert_match "Nothing was changed.", error.message
    assert_equal 0, reads
    assert_equal before, contacts
  end

  test "it refuses where the environment does not say this is the rehearsal: a developer's machine, the test site, the live site" do
    assert_refused "HICOACH_REHEARSAL_DATABASE is not set", {}
    assert_nil Scrub.from({})
  end

  test "it refuses where the rehearsal's setting names another database than this one" do
    assert_refused "names another database", rehearsal.merge(Scrub::SITE => "v2_rehearsal")
    assert_refused "names another database", rehearsal.merge(Scrub::SITE => "1")
  end

  test "on a deployed site it refuses a database that is not named as a rehearsal, whatever the settings say" do
    Rails.env.stub(:production?, true) do
      assert_refused "not named as a rehearsal", rehearsal
    end
  end

  test "on a deployed site a name that only contains the word rehearsal is not the rehearsal" do
    Rails.env.stub(:production?, true) do
      %w[rehearsal_copy_of_live hicoach_production_prerehearsal v2_rehearsal_old].each do |name|
        ApplicationRecord.connection.stub(:current_database, name) do
          assert_refused "not named as a rehearsal", { Scrub::SITE => name }
        end
      end
    end
  end

  test "on a deployed site it runs in the database that is named as the rehearsal and that the setting names" do
    Rails.env.stub(:production?, true) do
      ApplicationRecord.connection.stub(:current_database, "v2_rehearsal") do
        Run.call(write: true, scrub: Scrub.new(env: { Scrub::SITE => "v2_rehearsal" }))
      end
    end

    assert_empty addresses.grep_v(MADE_UP)
  end

  test "it refuses where anything says payments are live" do
    assert_refused "AIRWALLEX_LIVE is set", rehearsal(AIRWALLEX_LIVE: "1")
    assert_refused "AIRWALLEX_LIVE is set", rehearsal(AIRWALLEX_LIVE: "0")
  end

  test "it refuses on the test site" do
    assert_refused "this is the test site", rehearsal(HICOACH_STAGING: "1")
  end

  test "it refuses a database that holds no import, whatever the environment says" do
    before = contacts

    error = assert_raises(Scrub::Refused) { Run.call(write: true, steps: [], scrub: scrub) }

    assert_match "holds no import from v1", error.message
    assert_equal before, contacts
  end

  test "a keep list must be a few whole addresses, and a refusal never repeats what was given" do
    domain = assert_raises(Scrub::Refused) { scrub(keep: "lisa.moh@oldapp.example,@oldapp.example") }
    assert_match "Entry 2 of V1_KEEP_EMAILS is not one email address", domain.message
    assert_no_match(/oldapp/, domain.message)

    many = assert_raises(Scrub::Refused) { scrub(keep: (1..6).map { "person#{_1}@oldapp.example" }.join(",")) }
    assert_match "at most 5", many.message
    assert_no_match(/oldapp/, many.message)
  end

  test "a keep list without the rehearsal's setting is refused, so nobody believes a scrub ran" do
    error = assert_raises(Scrub::Refused) { Scrub.from(Scrub::KEEP => "lisa.moh@oldapp.example") }
    assert_no_match(/oldapp/, error.message)
  end

  # ---- the plain import, as on cutover night ----

  test "an import that is given no scrub replaces nothing" do
    numbers = User.pluck(:whatsapp_number)
    real = addresses

    report = Run.call(write: true)

    assert_nil report.contacts
    assert_no_match(/scrub/, report.to_s)
    assert_equal "lisa.moh@oldapp.example", moved(:lisa).email
    assert_empty real - addresses
    assert_empty addresses.grep(/invalid/)
    assert_empty numbers.compact - User.pluck(:whatsapp_number).compact
    assert_equal "+6591234567", moved(:lisa).whatsapp_number
  end

  test "an import with no scrub into a database named as a rehearsal is refused, dry run or not" do
    before = contacts

    %w[v2_rehearsal v2_rehearsal_new hicoach_rehearsal].each do |name|
      ApplicationRecord.connection.stub(:current_database, name) do
        [ true, false ].each do |write|
          error = assert_raises(Scrub::Refused) { Run.call(write: write) }
          assert_match "named as a rehearsal", error.message
        end
      end
    end

    assert_equal before, contacts
  end
end
