module Import
  module V1
    # People and sign-in: v1's users become v2's users (docs/superpowers/plans/2026-12-12-v1-import.md,
    # piece 1; docs/migration/v1-findings.md, section 3, "Accounts"). Coach profiles, learners, roles
    # and WhatsApp numbers come with the pieces that import them.
    #
    # Left out, with the reason code the report counts:
    #   closed_in_v1         the person deleted their account (findings 9.15)
    #   never_confirmed      the email was never confirmed, so nobody ever signed in with it
    #   staff_account        a v1 admin who is neither a coach nor a student: v2's staff are on its own
    #                        staff list. An admin who also coaches or learns is moved like anyone else.
    #   no_valid_email       no email, or not the shape of one
    #   test_account         a made-up account of HiCoach's own (findings, "Test data")
    #   email_shared_in_v1   several accounts whose emails differ only by capital letters
    #   switched_off_in_v1_login_in_v2   switched off in v1, and v2 already has a login with this
    #                        email, open or switched off. The import changes nothing on a login v2
    #                        has, so a person settles it.
    #
    # An account v1 had switched off (by an admin, or marked not active) is written switched off
    # (Identity::Access; findings 9.15) and counted in the note written_switched_off. One that is also
    # in a group above is left out for that reason.
    #
    # Joined, not written: joined_existing_login, when v2 already has a login with this email (a staff
    # member who signed in to v2 before the import and is also a v1 coach). The v1 id is recorded
    # against that login, so later pieces attach the coach profile, credit and lessons to it, and
    # nothing on the login is changed.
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
      STAFF = <<~SQL.freeze
        SELECT ur.user_id FROM users_roles ur JOIN roles r ON r.id = ur.role_id
        GROUP BY ur.user_id
        HAVING bool_or(r.name = 'admin') AND NOT bool_or(r.name IN ('coach', 'student'))
      SQL
      COACHES = "SELECT user_id FROM coaches WHERE deleted_at IS NULL".freeze
      COUNT = "SELECT count(*) FROM users".freeze

      def initialize(test_accounts: TEST_ACCOUNTS)
        @test_accounts = test_accounts
      end

      def call(report)
        people = Source.rows(USERS).each { _1["email"] = _1["email"].to_s.strip.downcase }
        staff = Source.rows(STAFF).to_set { _1["user_id"] }
        skipped = people.to_h { [ _1["id"], own_reason(_1, staff) ] }.compact
        skipped.merge!(shared_emails(people.reject { skipped.key?(_1["id"]) }))
        in_v2 = existing_logins(people.reject { skipped.key?(_1["id"]) })
        people.each { skipped[_1["id"]] = "switched_off_in_v1_login_in_v2" if in_v2.key?(_1["id"]) && switched_off?(_1) }
        joined = in_v2.except(*skipped.keys)

        kept = people.reject { skipped.key?(_1["id"]) || joined.key?(_1["id"]) }
        now = Time.current
        users = kept.map { user(_1, now) }
        users.each_slice(1000) { User.insert_all!(_1) }
        record(kept.zip(users).to_h { |person, user| [ person["id"], user[:id] ] }.merge(joined), skipped)

        report.add("users", in_v1: Source.rows(COUNT).first["count"], written: users.size, skipped: skipped.values.tally,
                            joined: { "joined_existing_login" => joined.size }.reject { |_, count| count.zero? },
                            notes: notes(kept, users))
      end

      def test_account?(email)
        @test_accounts.any? { |entry| entry.start_with?("@") ? email.end_with?(entry) : email == entry }
      end

      private

      def own_reason(person, staff)
        if person["deleted_at"] then "closed_in_v1"
        elsif person["confirmed_at"].nil? then "never_confirmed"
        elsif staff.include?(person["id"]) then "staff_account"
        elsif !person["email"].match?(EMAIL) then "no_valid_email"
        elsif test_account?(person["email"]) then "test_account"
        end
      end

      def switched_off?(person) = person["deactivate_at"].present? || !person["active"]

      # v2 keeps one login per email, in small letters. Which of two v1 accounts is the real one can't
      # be told from the data, so neither is written: a person settles it in v1 before the last run.
      # Where all but one are switched off, the open one is the real one and is written as before.
      def shared_emails(people)
        people.group_by { _1["email"] }.values.select(&:many?).flat_map do |group|
          open = group.reject { switched_off?(_1) }
          open.one? ? group - open : group
        end.to_h { [ _1["id"], "email_shared_in_v1" ] }
      end

      # v1 id => the id of the login v2 already has for that email: the one that isn't closed, where it has two (it comes last).
      def existing_logins(people)
        logins = User.where("lower(email) IN (?)", people.map { _1["email"] }).order(:closed_at).pluck(Arel.sql("lower(email)"), :id).to_h
        people.filter_map { |person| [ person["id"], logins[person["email"]] ] if logins.key?(person["email"]) }.to_h
      end

      # google_uid and apple_uid stay empty: v2 fills them only after checking a sign-in itself. What
      # v1 held is kept beside them, unread by sign-in (findings 9.12).
      # switched_off_at is the day v1 switched it off, or the time of this run where v1 kept no day.
      # A login with no name is asked for one at its first sign-in (name_needed; findings 9.14). Until then it is
      # "New student", so nobody is shown a part of its email. A coach's can't be: their page and its address
      # are made from it, so theirs is still the start of the email, and the check lists them to be named in v1 first.
      # A name longer than v2 takes is cut.
      def user(person, now)
        { id: SecureRandom.uuid, email: person["email"],
          switched_off_at: (person["deactivate_at"] || now if switched_off?(person)),
          name: (name(person).presence || no_name(person)).first(User::NAME_MAX).strip, name_needed: name(person).blank?,
          encrypted_password: person["encrypted_password"].to_s[BCRYPT],
          v1_google_uid: person["google_uid"].presence, v1_apple_uid: person["apple_uid"].presence,
          roles: [], created_at: person["created_at"], updated_at: person["updated_at"] }
      end

      def no_name(person) = coaches.include?(person["id"]) ? person["email"].split("@").first : LessonLinks::Create::NEW_STUDENT

      def coaches = @coaches ||= Source.rows(COACHES).to_set { _1["user_id"] }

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
          "apple_id_kept_aside" => users.count { _1[:v1_apple_uid] },
          "written_switched_off" => users.count { _1[:switched_off_at] } }.reject { |_, count| count.zero? }
      end
    end
  end
end
