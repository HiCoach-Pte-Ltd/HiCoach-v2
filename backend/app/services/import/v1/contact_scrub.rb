module Import
  module V1
    # The rehearsal's contact scrub (docs/migration/rehearsal-copy-plan.md, section 4): in a rehearsal
    # v2, every email address becomes a made-up one that cannot receive mail and every phone number is
    # blanked, so a key added to the rehearsal site by mistake would still find nobody real to reach.
    #
    # It runs only as the last step of the import, inside the import's own transaction
    # (Import::V1::Run): the rehearsal v2 never holds a real address, not even for a moment, and a
    # dry run counts what a real run would change. It refuses to run alone, or twice: Run must have
    # checked it while the database held no import. The live v2 refuses a second import once it holds
    # one, and is not named as the rehearsal, so the scrub cannot run there after cutover.
    #
    # It refuses, and changes nothing, unless all of these hold:
    #   - HICOACH_REHEARSAL_DATABASE is set and names the very database this is connected to. Only the
    #     rehearsal site is given it (deploy/rehearsal/setup.sh). A copy of the setting on another
    #     site names the wrong database there.
    #   - on a deployed site (Rails runs as production on the live site, the test site and the
    #     rehearsal site alike), that database is named exactly DATABASE. No setting changes this.
    #   - AIRWALLEX_LIVE is not set at all: where payments are live, real people sign in.
    #   - HICOACH_STAGING is not set: the test site's sample logins must keep their addresses.
    #   - the database holds an import (v1_imports has rows).
    #
    # V1_KEEP_EMAILS is the keep list: up to MOST_KEPT whole addresses, comma separated. A login with
    # one of them keeps its row as it is, and so does any other row that holds that address. It is
    # read from the environment at run time and never printed, logged or written anywhere.
    #
    # What it leaves: words people typed (chat messages, notes, reasons, names). v2 never sends to
    # anything inside them. And the columns in LEFT, each for the reason beside it.
    #
    # A new column that looks like a contact fails test/services/import/v1/contact_columns_test.rb
    # until it is in RULES or in LEFT.
    class ContactScrub
      class Refused < StandardError; end
      # After the scrub, an address that is not on the keep list still does not end ".invalid".
      class StillReal < StandardError; end

      SITE = "HICOACH_REHEARSAL_DATABASE".freeze
      KEEP = "V1_KEEP_EMAILS".freeze
      # Every kept address is a real one left in place, so the list stays short. The plan keeps one, the owner's.
      MOST_KEPT = 5
      # No mail can be delivered to a name under ".invalid" (RFC 2606).
      DOMAIN = "rehearsal.invalid".freeze

      # One column and what becomes of it.
      #   to       SQL for the new value, made from the row's own id so a second run changes nothing
      #   keep_by  the email column of the same table: a row whose address there is on the keep list
      #            is left. nil: every row is changed.
      #   only     SQL that narrows which rows are changed
      #
      # Its SQL is made only from what is written in this file. The keep list is the value $1, sent
      # beside the SQL and never inside its text.
      Rule = Data.define(:table, :column, :to, :keep_by, :only) do
        def name = "#{table}.#{column}"
        def address? = keep_by == column

        # True for a row whose address is on the keep list, false (never NULL) for every other row. A
        # row with no address gives NULL: without the coalesce, "NOT kept" would then be NULL too and
        # the row would be spared.
        def kept = "coalesce(lower(btrim(#{keep_by})) = ANY (string_to_array($1, ',')), FALSE)"

        # The rows this rule changes. After the scrub there must be none left.
        def left = [ "#{column} IS DISTINCT FROM #{to}", only, ("NOT #{kept}" if keep_by) ].compact.join(" AND ")

        def change = "UPDATE #{table} SET #{column} = #{to} WHERE #{left}"
        def count_left = "SELECT count(*) FROM #{table} WHERE #{left}"
        def count_kept = "SELECT count(*) FROM #{table} WHERE #{kept}"
        def count_real = "SELECT count(*) FROM #{table} WHERE #{column} NOT LIKE '%.invalid' AND NOT #{kept}"
      end

      def self.address(table, word, column = "email")
        Rule.new(table:, column:, to: "'#{word}-' || id || '@#{DOMAIN}'", keep_by: column, only: nil)
      end

      def self.gone(table, column, to: "NULL", keep_by: nil) = Rule.new(table:, column:, to:, keep_by:, only: nil)

      # A reference that must stay filled and unique: one no outside service knows.
      MADE_UP = "'scrubbed-' || id".freeze

      RULES = [
        # A login with no name of its own was named after the start of its email (the import, and a
        # first Google or Apple sign-in). It gets the start of its made-up address instead. This rule
        # comes before the next one because it reads the old address.
        Rule.new(table: "users", column: "name", to: "'user-' || id", keep_by: "email",
                 only: "lower(name) = lower(split_part(email, '@', 1))"),
        address("users", "user"),
        gone("users", "whatsapp_number", keep_by: "email"),
        # The person's customer record at Airwallex, which holds their real contact details.
        gone("users", "airwallex_customer_id", keep_by: "email"),
        address("staff_members", "staff"),
        # A code waiting to be typed in, with the address it was emailed to. With the address gone no code matches it.
        address("email_codes", "code"),
        # Who is let in while HiCoach is closed for a short while.
        gone("pauses", "let_in_emails", to: "'{}'::varchar[]"),
        # Someone a coach meant to invite by WhatsApp. The column must stay filled, so it is emptied.
        gone("invited_students", "mobile", to: "''"),
        # The Google account a calendar is connected with, which is an address. Without the two tokens
        # v2 can neither read nor write that calendar. A calendar's id is often its owner's address.
        address("calendar_connections", "calendar", "google_account"),
        gone("calendar_connections", "access_token"),
        gone("calendar_connections", "refresh_token"),
        gone("calendar_connections", "hicoach_calendar_id"),
        gone("calendar_connections", "calendars", to: "'[]'::jsonb"),
        gone("calendar_connections", "blocking_ids", to: "'[]'::jsonb"),
        # The id the iPhone app made for a phone with Apple Calendar on. The import writes none (it is
        # turned on from a sign-in on the phone), so this only makes sure.
        Rule.new(table: "calendar_connections", column: "phone_id", to: MADE_UP, keep_by: nil, only: "phone_id IS NOT NULL"),
        # What ends a person's Sign in with Apple when they close. The import writes none, so this only makes sure.
        gone("apple_links", "refresh_token", to: MADE_UP),
        # What a hold or a charge is placed with: the person's saved card at Airwallex.
        gone("payment_cards", "consent_id", to: MADE_UP),
        gone("payment_cards", "payment_method_id"),
        # Where a payout is sent: the coach's bank account at Airwallex, and the copy a payout keeps of it.
        gone("coach_bank_accounts", "recipient_id", to: MADE_UP),
        gone("payouts", "recipient_id", to: MADE_UP),
        # A phone's push token at Firebase, which reaches that phone. The import writes none (v1's
        # tokens are not moved), so this only makes sure.
        gone("push_devices", "token", to: MADE_UP),
        # Staff changed a sign-in email (P54): the record keeps the old and new addresses. The import
        # writes none (it is a v2 admin action), so this only makes sure a rehearsal holds no real one.
        address("email_changes", "from", "from_email"),
        address("email_changes", "to", "to_email")
      ].freeze

      # Columns the guard test asks about that the scrub leaves as they are: the reason, then the columns.
      LEFT = {
        "An id Google or Apple gives at sign-in. Nothing can be sent to it, and the rehearsal checks that a moved login is found by it." =>
          %w[users.google_uid users.apple_uid users.v1_google_uid users.v1_apple_uid],
        "The record of a past payment, refund, dispute or payout at Airwallex. It is not a way to start a new one, " \
        "and v1 took its payments elsewhere, so the import writes none." =>
          %w[card_payments.intent_id class_months.intent_id package_purchases.intent_id card_refunds.airwallex_id
             card_refunds.airwallex_status card_disputes.airwallex_id card_disputes.recorded_refunds payouts.airwallex_id payouts.airwallex_status],
        "An event v2 wrote into a calendar, and the words it wrote there. Without the connection's tokens, which the scrub removes, " \
        "v2 cannot open it at Google; an iPhone's is known by a key v2 made, which reaches nobody." =>
          %w[calendar_events.google_event_id calendar_events.written],
        "A sign-in v2 gave out itself. It reaches nobody outside v2." => %w[allowlisted_jwts.jti],
        "A place on Google Maps: a court, or where a coach sets out from. Nothing is sent to a street address." =>
          %w[places.google_place_id places.address],
        "Prices and charges, in cents." =>
          %w[coach_profiles.surcharge_tiers lessons.surcharge_tiers recurring_series.surcharge_tiers coach_sports.class_rates
             lessons.class_rates recurring_series.class_rates group_class_series.rates group_class_series.next_rates
             group_classes.rates],
        "What happened to a lesson, or what a notice says: times, reasons, counts and names. v2 puts no address or number in it." =>
          %w[lesson_events.data notifications.data lesson_changes.was lesson_changes.became],
        "What the last run of a money job couldn't do: kinds of records, their ids in v2, counts and times." => %w[job_runs.details],
        "The weather service's forecast." => %w[weather_feeds.payload],
        "A push v2 tried to send: the phone's row (its token is replaced above) and the app screen it opens. " \
        "The import writes none, and a phone whose token is replaced can't be reached." =>
          %w[push_messages.push_device_id push_messages.address],
        "A time, not an address." =>
          %w[calendar_connections.token_expires_at notifications.emailed_at notifications.email_skipped_at
             users.reminder_emails_stopped_at],
        "Yes or no: whether Apple Calendar was on when staff switched the account off." => %w[account_switches.apple_calendar_was_on],
        "When staff dealt with a coach's report of a review, and which staff login: \"handled\", not a social handle." =>
          %w[review_reports.handled_at review_reports.handled_by_id],
        # The job queue's, the cache's and the live connection's own tables (db/queue_schema.rb,
        # cache_schema.rb, cable_schema.rb). A queued job's arguments can name a mail's recipient.
        "Rails' own job queue, cache and live connection. The import writes none of them and queues no job." =>
          %w[solid_queue_failed_executions.error solid_queue_jobs.arguments solid_queue_processes.metadata
             solid_queue_recurring_tasks.arguments solid_queue_recurring_tasks.description solid_queue_batches.on_finish
             solid_queue_batches.on_success solid_queue_batches.on_failure solid_queue_batches.metadata
             solid_cache_entries.key solid_cache_entries.value solid_cable_messages.channel solid_cable_messages.payload]
      }.freeze

      # How many addresses on the keep list are a login's.
      FOUND = "SELECT count(DISTINCT lower(btrim(email))) FROM users WHERE lower(btrim(email)) = ANY (string_to_array($1, ','))".freeze

      # What a run did, in counts only. columns: "users.email" => { changed:, kept: }, where kept is
      # nil for a column that is not an address.
      Counts = Data.define(:columns, :keep_given, :keep_found)

      # The scrub for this environment, or nil where the environment does not name a rehearsal.
      def self.from(env)
        return new(env:) if env[SITE].present?
        raise Refused, "#{KEEP} is set but #{SITE} is not, so no contact would be replaced. Nothing was done." if env[KEEP].present?
      end

      # The rehearsal's database, by its whole name (deploy/rehearsal/setup.sh, V2_DATABASE). A name that
      # only contains the word, such as a copy of the live database, is not it.
      DATABASE = "v2_rehearsal".freeze

      def self.rehearsal?(database) = database == DATABASE

      # An import with no scrub must never write into a rehearsal, nor into anything named like one,
      # such as a second rehearsal database.
      def self.check_plain_import!(database = ApplicationRecord.connection.current_database)
        return unless database.include?("rehearsal")

        raise Refused, "This database is named as a rehearsal, and an import into a rehearsal must replace every " \
                       "contact. #{SITE} is not set, so the import did not start."
      end

      # For a step after the import that writes what an outside service knows a person by (Cards): a rehearsal is any
      # site that is told so (SITE, as in .from) and any database named like one.
      def self.check_no_rehearsal!(env = ENV)
        return check_plain_import! if env[SITE].blank?

        raise Refused, "#{SITE} is set, so this is a rehearsal and only a dry run works here. Nothing was done."
      end

      def initialize(env:)
        @env = env
        @keep = keep_list(env[KEEP])
      end

      # What the environment says, before anything is read or written. Run calls it first, while the
      # database holds no import yet; the scrub then runs only as that import's last step.
      def check_site!
        check_env!
        @before_import = !V1Import.exists?
      end

      # Once only, after check_site!. This stops a scrub being run again by mistake, or on its own on a
      # database that already held an import. It does not stop someone set on it in a console: on the
      # live v2 what stops that is check_env!, the exact database name and the setting only the
      # rehearsal site has.
      def call
        check_env!
        before_import, @before_import = @before_import, false
        refuse "The contact scrub only runs once, as the last step of an import into an empty v2." unless before_import

        Quiet.during do
          Run.without_sql_log do
            ApplicationRecord.transaction do
              refuse "This database holds no import from v1, so there is nothing to scrub." unless V1Import.exists?

              columns = RULES.to_h do |rule|
                [ rule.name, { changed: connection.exec_update(*with_keep(rule.change)), kept: (count(rule.count_kept) if rule.address?) } ]
              end
              RULES.each { raise StillReal, _1.name if count(_1.count_left).positive? }
              RULES.select(&:address?).each { raise StillReal, _1.name if count(_1.count_real).positive? }
              Counts.new(columns:, keep_given: @keep.size, keep_found: count(FOUND))
            end
          end
        end
      end

      private

      def check_env!
        refuse "The contact scrub only runs on the rehearsal site, and #{SITE} is not set." if @env[SITE].blank?
        database = connection.current_database
        refuse "#{SITE} names another database than the one this is connected to." unless @env[SITE] == database
        if Rails.env.production? && !self.class.rehearsal?(database)
          refuse "This is a deployed site whose database is not named as a rehearsal, and the contact scrub runs in no other."
        end
        refuse "AIRWALLEX_LIVE is set, and the contact scrub never runs where payments are live." if @env["AIRWALLEX_LIVE"].present?
        refuse "HICOACH_STAGING is set: this is the test site, whose sample logins must keep their addresses." if @env["HICOACH_STAGING"].present?
      end

      def connection = ApplicationRecord.connection

      def refuse(why) = raise(Refused, "#{why} Nothing was changed.")

      # Whole addresses only: "@example.com" would keep everyone on a domain.
      def keep_list(text)
        entries = text.to_s.split(",").map { _1.strip.downcase }.compact_blank.uniq
        entries.each_with_index do |entry, index|
          refuse "Entry #{index + 1} of #{KEEP} is not one email address." unless entry.match?(People::EMAIL)
        end
        refuse "#{KEEP} holds #{entries.size} addresses, and at most #{MOST_KEPT} may be kept." if entries.size > MOST_KEPT
        entries
      end

      # The SQL, its name in a log, and the keep list as the value for $1 where the SQL has one. The
      # list travels beside the SQL: a database that logs the text of a statement that failed then
      # logs no address from it. No address holds a comma, because the list was split on them.
      def with_keep(text) = [ text, "Contact scrub", text.include?("$1") ? [ @keep.join(",") ] : [] ]

      def count(text) = connection.select_value(*with_keep(text))
    end
  end
end
