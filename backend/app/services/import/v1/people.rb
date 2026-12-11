module Import
  module V1
    # People and sign-in: v1's users become v2's users (docs/superpowers/plans/2026-12-12-v1-import.md,
    # piece 1; docs/migration/v1-findings.md, section 3, "Accounts"). Coach profiles, learners, roles
    # and WhatsApp numbers come with the pieces that import them.
    #
    # Left out, with the reason code the report counts:
    #   closed_in_v1         the person deleted their account (findings 9.15)
    #   switched_off_in_v1   an admin switched it off: v2 has no such state yet (findings 9.15)
    #   never_confirmed      the email was never confirmed, so nobody ever signed in with it
    #   staff_account        a v1 admin: v2's staff are on its own staff list
    #   no_valid_email       no email, or not the shape of one
    #   test_account         a made-up account of HiCoach's own (findings, "Test data")
    #   email_shared_in_v1   several live accounts whose emails differ only by capital letters
    #   email_already_in_v2  v2 already has a login with this email
    class People
      # An "@domain" entry is every address on that domain; any other entry is one address.
      TEST_ACCOUNTS = %w[@hicoach.com].freeze
      # The shape v2 itself asks of an email (config/initializers/devise.rb).
      EMAIL = /\A[^@\s]+@[^@\s]+\z/
      # A bcrypt hash, which is what Devise makes in v1 and in v2 (neither adds a pepper), so it
      # carries over as it is and the old password keeps working.
      BCRYPT = %r{\A\$2[aby]\$\d\d\$[./A-Za-z0-9]{53}\z}

      USERS = <<~SQL.freeze
        SELECT id, email, encrypted_password, first_name, last_name, google_uid, apple_uid,
               active, confirmed_at, deleted_at, deactivate_at, created_at, updated_at
        FROM users ORDER BY created_at, id
      SQL
      STAFF = "SELECT DISTINCT ur.user_id FROM users_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.name = 'admin'".freeze
      COUNT = "SELECT count(*) FROM users".freeze

      def initialize(test_accounts: TEST_ACCOUNTS)
        @test_accounts = test_accounts
      end

      def call(report)
        people = Source.rows(USERS).each { _1["email"] = _1["email"].to_s.strip.downcase }
        staff = Source.rows(STAFF).to_set { _1["user_id"] }
        skipped = people.to_h { [ _1["id"], own_reason(_1, staff) ] }.compact
        skipped.merge!(email_clashes(people.reject { skipped.key?(_1["id"]) }))

        kept = people.reject { skipped.key?(_1["id"]) }
        users = kept.map { user(_1) }
        users.each_slice(1000) { User.insert_all!(_1) }
        record(kept.zip(users).to_h { |person, user| [ person["id"], user[:id] ] }, skipped)

        report.add("users", in_v1: Source.rows(COUNT).first["count"], written: users.size, skipped: skipped.values.tally,
                            notes: notes(kept, users))
      end

      private

      def own_reason(person, staff)
        if person["deleted_at"] then "closed_in_v1"
        elsif person["deactivate_at"] || !person["active"] then "switched_off_in_v1"
        elsif person["confirmed_at"].nil? then "never_confirmed"
        elsif staff.include?(person["id"]) then "staff_account"
        elsif !person["email"].match?(EMAIL) then "no_valid_email"
        elsif test_account?(person["email"]) then "test_account"
        end
      end

      def test_account?(email)
        @test_accounts.any? { |entry| entry.start_with?("@") ? email.end_with?(entry) : email == entry }
      end

      # v2 keeps one login per email, in small letters. Which of two v1 accounts is the real one can't
      # be told from the data, so neither is written: a person settles it in v1 before the last run.
      def email_clashes(people)
        shared = people.group_by { _1["email"] }.select { |_, same| same.many? }.keys.to_set
        taken = User.where("lower(email) IN (?)", people.map { _1["email"] }).pluck(Arel.sql("lower(email)")).to_set
        people.filter_map do |person|
          reason = if shared.include?(person["email"]) then "email_shared_in_v1"
          elsif taken.include?(person["email"]) then "email_already_in_v2"
          end
          [ person["id"], reason ] if reason
        end.to_h
      end

      # google_uid and apple_uid stay empty: v2 fills them only after checking a sign-in itself. What
      # v1 held is kept beside them, unread by sign-in (findings 9.12).
      def user(person)
        { id: SecureRandom.uuid, email: person["email"],
          name: name(person).presence || person["email"].split("@").first,
          encrypted_password: person["encrypted_password"].to_s[BCRYPT],
          v1_google_uid: person["google_uid"].presence, v1_apple_uid: person["apple_uid"].presence,
          roles: [], created_at: person["created_at"], updated_at: person["updated_at"] }
      end

      def name(person) = person.values_at("first_name", "last_name").join(" ").squish

      def record(written, skipped)
        now = Time.current
        rows = written.map { |v1_id, v2_id| { v1_id:, v2_table: "users", v2_id:, skip_reason: nil } } +
               skipped.map { |v1_id, reason| { v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason } }
        rows.each_slice(1000) { |slice| V1Import.insert_all!(slice.map { _1.merge(v1_table: "users", created_at: now) }) }
      end

      def notes(kept, users)
        { "name_from_email" => kept.count { name(_1).blank? },
          "password_not_carried" => users.count { _1[:encrypted_password].nil? },
          "google_id_kept_aside" => users.count { _1[:v1_google_uid] },
          "apple_id_kept_aside" => users.count { _1[:v1_apple_uid] } }.reject { |_, count| count.zero? }
      end
    end
  end
end
