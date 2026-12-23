module Import
  module V1
    # Weekly lessons (docs/superpowers/plans/2026-12-12-v1-import.md, piece 6; docs/migration/v1-findings.md,
    # section 4, "The import rule", steps 1 to 4). Runs after Coaches and Students. Writes the series only:
    # piece 7 attaches the weeks v1 booked, and the fill forward (step 9) makes the weeks after them.
    #
    # The time is v1's next week in Singapore time: its weekday and start, and the full length of its slots
    # (findings 9.9). The series is active, or waiting for the coach when its only booking is the first one
    # and the coach hasn't answered it. It starts on the Singapore date of v1's first lesson (the
    # first one booked, where v1 kept no start), at the coach's rate now (v1 locks no rate), with v1's one
    # cancellation window (the late_policy setting, 24 hours unless set), at the student's default address. A
    # weekly lesson with no week booked for over 3 weeks moves like the others (Joshua, 18 Dec 2026, findings 9.18).
    #
    # One whose only booking came to nothing (cancelled, refunded, never paid for or deleted) moves too,
    # waiting for the coach (Joshua, 22 Dec 2026, "Move both to v2"; findings 9.8). It counts as asked on the
    # day of the import, with its first lesson ASKED_AGAIN_DAYS or more ahead: on v1's own dates
    # Requests::Lapse would cancel it within a minute of going live.
    #
    # Left out, with the reason code the report counts:
    #   deleted_in_v1, not_running_in_v1     v1 shows it stopped; its bookings come over with the past lessons
    #   coach_not_moved, student_not_moved   piece 3 or 4 left one side out
    #   account_switched_off                 the coach's or the student's login is switched off (plan, piece 6)
    #   coach_has_no_rate                    v2 needs a rate for the lessons it makes
    # Set aside for a person to check with the coach (findings, section 4, step 2):
    #   next_time_in_the_past                v1 stopped booking it (fault 2)
    #   crosses_8am_singapore                its slots cross midnight UTC, which v1 can't rebook (fault 1)
    #   slots_not_back_to_back
    #   slots_not_readable                   no slots, or one with no start or end, so its length can't be told
    #   latest_booking_off_pattern           a different Singapore weekday, or over 30 minutes from the usual start
    class WeeklyLessons
      WEEKLY = <<~SQL.freeze
        SELECT r.id, r.coach_id, r.student_id, r.status, r.interval, r.deleted_at, r.recurrence_times::text AS slots, r.created_at,
               (coalesce(r.start_time, least(r.next_time, first.start_at)) AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')::date::text AS starts_on,
               to_char(r.next_time AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore', 'ID HH24 MI') AS usual,
               extract(epoch FROM r.next_time)::bigint AS next_at
        FROM recurring_lessons r
        LEFT JOIN LATERAL (SELECT b.start_at FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
                           WHERE i.recurring_lesson_id = r.id ORDER BY i.created_at, i.id LIMIT 1) first ON true
        ORDER BY r.created_at, r.id
      SQL
      # The bookings of each weekly lesson, first made first.
      WEEKS = <<~SQL.freeze
        SELECT i.recurring_lesson_id, b.status, b.deleted_at,
               to_char(b.start_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore', 'ID HH24 MI') AS starts
        FROM recurring_lesson_items i JOIN bookings b ON b.id = i.booking_id
        ORDER BY i.recurring_lesson_id, i.created_at, i.id
      SQL
      ADDRESSES = <<~SQL.freeze
        SELECT locationable_id AS student_id, coalesce(nullif(btrim(address), ''), nullif(btrim(display_name), '')) AS name
        FROM locations WHERE locationable_type = 'Student'
        ORDER BY locationable_id, is_default DESC NULLS LAST, created_at, id
      SQL
      LATE_POLICY = "SELECT value FROM platform_settings WHERE key = 'late_policy' ORDER BY updated_at DESC LIMIT 1".freeze
      ASKED_AGAIN_DAYS = 7
      NOT_TAKEN = %w[cancelled refunded booked].freeze

      def call(report)
        @now = Time.current
        rows = Source.rows(WEEKLY)
        weeks = Source.rows(WEEKS).group_by { _1["recurring_lesson_id"] }
        addresses = Source.rows(ADDRESSES).group_by { _1["student_id"] }.transform_values { _1.first["name"] }
        window = Source.rows(LATE_POLICY).first&.dig("value").to_s[/\A\d+\z/]&.to_i || 24
        tennis = Sport.where("lower(name) = 'tennis'").pick(:id)
        profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        learners = V1Import.where(v1_table: "students", v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        payers = Learner.where(id: learners.values.uniq).pluck(:id, :user_id).to_h
        coaches = CoachProfile.where(id: profiles.values).index_by(&:id)
        off = User.where(id: payers.values + coaches.values.map(&:user_id)).merge(Identity::Access.shut).pluck(:id).to_set
        rates = CoachSport.where(coach_profile_id: profiles.values, sport_id: tennis).pluck(:coach_profile_id, :hourly_rate_cents).to_h

        written = {}
        asked_again = 0
        skipped = rows.to_h do |row|
          coach = coaches[profiles[row["coach_id"]]]
          learner = learners[row["student_id"]]
          slots = read_slots(row["slots"])
          booked = weeks.fetch(row["id"], [])
          reason = if row["deleted_at"] then "deleted_in_v1"
          elsif row["status"] != "processing" || row["interval"] != "weekly" then "not_running_in_v1"
          elsif coach.nil? then "coach_not_moved"
          elsif learner.nil? then "student_not_moved"
          elsif off.include?(coach.user_id) || off.include?(payers[learner]) then "account_switched_off"
          elsif rates[coach.id].nil? then "coach_has_no_rate"
          else set_aside(row, slots, booked)
          end
          next [ row["id"], reason ] if reason

          weekday, hour, min = row["usual"].split.map(&:to_i)
          unanswered = never_taken?(booked)
          asked_again += 1 if unanswered
          written[row["id"]] = {
            id: SecureRandom.uuid, coach_profile_id: coach.id, sport_id: tennis, learner_id: learner, payer_id: payers[learner],
            weekday:, start_minute: hour * 60 + min, duration_minutes: slots.sum { _2 - _1 }, starts_on: unanswered ? next_start(weekday) : row["starts_on"],
            status: unanswered || waiting?(booked) ? "waiting_for_coach" : "active", repeats: "weekly", court_booker: "student",
            rate_cents: rates[coach.id], **coach.booked_settings, cancellation_window_hours: window, cancellation_night_before_minute: nil,
            location_name: addresses[row["student_id"]], created_at: unanswered ? @now : row["created_at"], updated_at: @now
          }
          [ row["id"], nil ]
        end.compact
        RecurringSeries.insert_all!(written.values) if written.any?

        records = written.map { |v1_id, series| { v1_table: "recurring_lessons", v1_id:, v2_table: "recurring_series", v2_id: series[:id], skip_reason: nil, created_at: @now } } +
                  skipped.map { |v1_id, reason| { v1_table: "recurring_lessons", v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } }
        V1Import.insert_all!(records) if records.any?
        report.add("recurring_lessons", in_v1: rows.size, written: written.size, skipped: skipped.values.tally,
                                        notes: { "waiting_for_coach" => written.values.count { _1[:status] == "waiting_for_coach" },
                                                 "asked_again_with_a_new_first_date" => asked_again }.reject { |_, n| n.zero? })
      end

      private

      # [ [ from, to ], ... ] in minutes after midnight UTC; nil when there are none or one can't be read.
      def read_slots(text)
        list = JSON.parse(text.presence || "null")
        return unless list.is_a?(Array) && list.any? && list.all?(Hash)

        slots = list.map { [ minute(_1["start_time"]), minute(_1["end_time"]) ] }
        slots if slots.flatten.all?
      end

      # "HH:MM" in UTC as minutes after midnight UTC, or nil.
      def minute(text)
        text.to_s.match(/\A(\d{1,2}):(\d{2})/) { _1[1].to_i * 60 + _1[2].to_i }
      end

      # The reason a person must check it, or nil. v1's job looks from today 00:00 UTC on, never behind.
      def set_aside(row, slots, booked)
        return "next_time_in_the_past" if row["next_at"].nil? || row["next_at"].to_i < @now.utc.beginning_of_day.to_i

        weekday, hour, min = row["usual"].split.map(&:to_i)
        # A booking with no start says nothing about the pattern.
        taken = booked.reject { _1["deleted_at"] || _1["starts"].nil? || NOT_TAKEN.include?(_1["status"]) }
        if slots.nil? then "slots_not_readable"
        elsif slots.any? { |from, to| to <= from } || slots.any? { _1.first < slots.first.first } then "crosses_8am_singapore"
        elsif slots.each_cons(2).any? { |(_, to), (from, _)| from != to } then "slots_not_back_to_back"
        elsif (latest = taken.last) && off_pattern?(latest["starts"], weekday, hour * 60 + min) then "latest_booking_off_pattern"
        end
      end

      def off_pattern?(starts, weekday, start_minute)
        day, hour, min = starts.split.map(&:to_i)
        day != weekday || (hour * 60 + min - start_minute).abs > 30
      end

      # Only the first booking, and it came to nothing.
      def never_taken?(booked) = booked.size == 1 && (booked.first["deleted_at"].present? || NOT_TAKEN.include?(booked.first["status"]))

      # The first of the weekday that leaves the coach ASKED_AGAIN_DAYS to answer.
      def next_start(weekday)
        from = @now.in_time_zone.to_date + ASKED_AGAIN_DAYS
        from + ((weekday - from.cwday) % 7)
      end

      # Only the first booking, still waiting for the coach's answer.
      def waiting?(booked) = booked.size == 1 && booked.first["status"] == "waiting_for_confirmation" && booked.first["deleted_at"].nil?
    end
  end
end
