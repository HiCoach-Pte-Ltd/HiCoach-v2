module Import
  module V1
    # Students: v1's students become v2's learners, each their own payer, and every coach and student who
    # share a booking, a wallet or a weekly lesson join that coach's Students list
    # (docs/superpowers/plans/2026-12-12-v1-import.md, piece 4; docs/migration/v1-findings.md, section 3,
    # "Accounts"). Runs after People and Coaches. v1 has no children and no parents, so none are made.
    #
    # Students left out, with the reason code the report counts:
    #   deleted_in_v1     the student row is deleted
    #   login_not_moved   piece 1 left the student's login out
    # Joined, not written:
    #   same_login_as_another_student_row   a second live student row for one login: the same person, so
    #                                       one learner for both
    #   learner_already_in_v2               the login already has its own learner in v2, which is kept
    #
    # The phone number becomes the login's WhatsApp number when it fits v2's format and the login has none
    # yet (note phone_did_not_fit otherwise). A login v2 already had keeps its own number and roles;
    # "student" is added. A coach's doesn't move, though they are a student too (note coach_types_their_own_number): students see it,
    # so the coach types it at their first sign-in, where they read who sees it (Joshua, 24 Dec 2026, P33).
    #
    # Under 18 by v1's birth date, with their own login (note under_18_with_own_login): the first sign-in asks for a
    # parent, who takes the login over (users.parent_needed, Identity::ParentTakesOver; note a_parent_is_asked_for).
    # A coach isn't asked: the login holds their coaching too, so staff write to them. The birth date isn't kept.
    class Students
      STUDENTS = <<~SQL.freeze
        SELECT id, user_id, phone_code, phone_number, deleted_at, created_at, updated_at,
               dob IS NOT NULL AND dob > (now() AT TIME ZONE 'Asia/Singapore')::date - interval '18 years' AS under_18
        FROM students ORDER BY created_at, id
      SQL
      # Who has met whom, and since when: each pair's first booking, else its first wallet or weekly lesson.
      PAIRS = <<~SQL.freeze
        SELECT coach_id, student_id,
               (coalesce(min(booked_at), min(other_at)) AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')::date::text AS joined_on FROM (
          SELECT coach_id, student_id, created_at AS booked_at, NULL::timestamp AS other_at FROM bookings WHERE deleted_at IS NULL
          UNION ALL SELECT coach_id, student_id, NULL, created_at FROM wallets
          UNION ALL SELECT coach_id, student_id, NULL, created_at FROM recurring_lessons WHERE deleted_at IS NULL
        ) met GROUP BY coach_id, student_id ORDER BY coach_id, student_id
      SQL

      def call(report)
        @now = Time.current
        @records = []
        learners = learners(report)
        pairs(report, learners)
        @records.each_slice(1000) { V1Import.insert_all!(_1) }
      end

      private

      # v1 student id => v2 learner id, for the students written or joined.
      def learners(report)
        students = Source.rows(STUDENTS)
        logins = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v1_id, :v2_id).to_h
        skipped = students.to_h do |row|
          [ row["id"], if row["deleted_at"] then "deleted_in_v1" elsif !logins.key?(row["user_id"]) then "login_not_moved" end ]
        end.compact
        live = students.reject { skipped.key?(_1["id"]) }.group_by { logins[_1["user_id"]] }

        # A login's own learner in v2, if any (the oldest, should a login have two).
        own = Learner.where(user_id: live.keys).order(:created_at, :id).pluck(:user_id, :id).reverse.to_h
        names = User.where(id: live.keys).pluck(:id, :name).to_h
        new_learners = {}
        learner_of = {}
        joined = Hash.new(0)
        live.each do |user_id, rows|
          id = own[user_id] || (new_learners[user_id] = SecureRandom.uuid)
          joined["learner_already_in_v2"] += rows.size if own[user_id]
          joined["same_login_as_another_student_row"] += rows.size - 1 unless own[user_id]
          rows.each { learner_of[_1["id"]] = id }
        end
        Learner.insert_all!(new_learners.map { |user_id, id| learner(id, user_id, names[user_id], live[user_id]) }) if new_learners.any?

        User.where(id: live.keys).where.not("'student' = ANY(roles)").update_all("roles = array_append(roles, 'student')")
        numbers = live.transform_values { |rows| rows.reverse.lazy.map { whatsapp(_1) }.find(&:itself) }
        coaches = User.where(id: CoachProfile.where(user_id: live.keys).select(:user_id), whatsapp_number: nil).ids
        numbers.compact.except(*coaches).group_by(&:last).each do |number, list|
          User.where(id: list.map(&:first), whatsapp_number: nil).update_all(whatsapp_number: number)
        end

        under_18 = live.select { |_, rows| rows.any? { truthy?(_1["under_18"]) } }.keys
        asked = User.where(id: under_18).where.not(id: CoachProfile.select(:user_id)).update_all(parent_needed: true)

        record("students", learner_of, skipped)
        report.add("students", in_v1: students.size, written: new_learners.size, skipped: skipped.values.tally,
                               joined: joined.reject { |_, n| n.zero? },
                               notes: { "coach_types_their_own_number" => numbers.compact.slice(*coaches).size,
                                        "phone_did_not_fit" => live.count { |user_id, rows| numbers[user_id].nil? && rows.any? { _1["phone_number"].present? } },
                                        "under_18_with_own_login" => under_18.size, "a_parent_is_asked_for" => asked }.reject { |_, n| n.zero? })
        learner_of
      end

      # The learner keeps the day the first student row was made; its name is the login's.
      def learner(id, user_id, name, rows)
        { id:, user_id:, name:, created_at: rows.first["created_at"], updated_at: rows.map { _1["updated_at"] }.max }
      end

      # v1 never checked the number: "+65" and "91234567", "65" and "9123 4567", "0065", the code in both ("+65" and "6591234567"),
      # the 0 people dial inside their own country ("+44" and "07700 900123"), or no code at all. A Singapore number that
      # isn't 8 digits after that is a mistake: it is left out, and its owner is asked for it at their first sign-in.
      def whatsapp(row)
        number = row["phone_number"].to_s.strip
        return nil if number.empty?

        unless number.start_with?("+")
          code = row["phone_code"].to_s.gsub(/\D/, "").sub(/\A0+/, "").presence || "65"
          digits = number.gsub(/\D/, "").delete_prefix("0")
          digits = digits.delete_prefix("65") if code == "65" && digits.length == 10
          number = "+#{code}#{digits}"
        end
        kept = WhatsappNumber.normalize(number)
        kept unless kept&.start_with?("+65") && kept.length != "+6591234567".length
      end

      # Every coach and student who met in v1 are the coach's student in v2, from the Singapore day of
      # their first booking (or of their first wallet or weekly lesson, where they never booked).
      def pairs(report, learners)
        rows = Source.rows(PAIRS)
        profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        payers = Learner.where(id: learners.values.uniq).pluck(:id, :user_id).to_h
        found = rows.map do |row|
          learner = learners[row["student_id"]]
          reason = if !profiles.key?(row["coach_id"]) then "coach_not_moved" elsif learner.nil? then "student_not_moved" end
          [ row, reason, ([ profiles[row["coach_id"]], payers[learner], learner ] unless reason) ]
        end
        existing = CoachStudent.where(coach_profile_id: profiles.values).pluck(:coach_profile_id, :payer_id, :learner_id).to_set
        # Two v1 students of one login are one learner: their pairs with a coach become one, from the earlier day.
        fresh = found.select { |_, reason, key| reason.nil? && !existing.include?(key) }.group_by { _1[2] }
                     .transform_values { |list| list.map { Date.iso8601(_1[0]["joined_on"]) }.min }
        CoachStudent.insert_all!(fresh.map do |(coach, payer, learner), joined_on|
          { coach_profile_id: coach, payer_id: payer, learner_id: learner, invited_by_coach: false, joined_on:, created_at: @now, updated_at: @now }
        end) if fresh.any?

        in_v2 = found.count { |_, reason, key| reason.nil? && existing.include?(key) }
        report.add("coach and student pairs", in_v1: rows.size, written: fresh.size,
                   skipped: found.filter_map { _2 }.tally,
                   joined: { "already_a_student_in_v2" => in_v2, "same_learner_as_another_pair" => found.count { _2.nil? } - in_v2 - fresh.size }.reject { |_, n| n.zero? })
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      def record(v1_table, written, skipped)
        @records.concat(written.map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table: "learners", v2_id:, skip_reason: nil, created_at: @now } })
        @records.concat(skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } })
      end
    end
  end
end
