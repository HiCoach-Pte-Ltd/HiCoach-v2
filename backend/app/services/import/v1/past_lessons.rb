module Import
  module V1
    # Past lessons, cancellations and penalty points (docs/superpowers/plans/2026-12-12-v1-import.md, piece 8;
    # docs/migration/v1-findings.md, section 3, "Lessons"). Runs after UpcomingLessons, and takes every
    # booking that step did not: the completed and the cancelled.
    #
    # A past lesson is history only. It comes in completed or cancelled, which v2 never holds, charges or
    # pays out, and it gets no credit rows (credit rule, step 6), only the minutes it says it was paid with
    # (credit_minutes). Its rate is worked out from v1's price, as for an upcoming lesson.
    #
    # Whether v1 was paid for it (Joshua, 21 Dec 2026: "yes"; lessons.paid_in_old_app, said by
    # Copy.old_app_paid; a lesson that says so is never charged for again and pays no coach). The reading is
    # Claude's choice, 21 Dec 2026:
    #   - paid: v1 holds a charge that went through for it (payment_transactions, "captured" and
    #     "succeeded"), or it was finished and booked with package credit (payment_type other than "card")
    #   - paid: a cancelled lesson booked with credit whose refund_amount says "No Credits". This reads v1's text as
    #     "no credit was given back". The findings list the text and not its meaning, so JOSHUA STILL CONFIRMS IT.
    #     Hours or minutes there mean the credit was given back; empty or anything else says nothing. The report
    #     counts each group (CREDIT_TEXTS)
    #   - a card lesson is read from the charge alone. refund_amount "$x" proves nothing (findings, money fault 5), and
    #     is_full_capture, v1's flag for a late cancellation charged in full, is no proof on its own that the money
    #     came: the report counts those with no charge that went through (full_charge_flag_with_no_charge)
    #   - not paid: a finished lesson with neither
    #   - nothing said: a cancelled lesson that cost nothing, and any lesson v1 refunded or still owed
    #     a refund on (is_refund, wait_refund): the v1 copy is the record for those
    #
    # A week of a moved weekly lesson joins its series, with the usual start v2 works out, so a cancelled
    # week still to come is never booked again. A week whose place piece 7 or an earlier booking took comes
    # in alone.
    #
    # A cancellation (Claude's choices, 21 Dec 2026, on the findings' mapping):
    #   - by the coach with no reason given: v1's own job, cancelling a request the coach never answered
    #     (no_answer_from_coach; v2 keeps these out of History, as lessons that were never booked)
    #   - a failed card: under "student", never failed_hold (findings 9.7), not late, with a note
    #   - weather: under who cancelled, with "weather" in the note, so no credit is given twice (9.6)
    #   - otherwise by who cancelled, the coach or the student; one cancelled by neither (HiCoach staff) goes
    #     under "coach" with a note, not late
    #   - late (inside_window) when it came inside v1's window before the start and, for the student's own,
    #     v1 was paid for it, read as above: v2 reads a student's late cancellation as charged, tells the student so and lets
    #     the coach give the lesson back as credit
    #
    # Left out, with the reason code the report counts:
    #   unpaid_checkout                      status "booked": never paid for, never a lesson
    #   refunded_by_hand                     set by hand in v1's admin panel; the v1 copy is the record
    #   still_open_after_its_end             v1 had not finished or cancelled it: settled by hand at cutover
    #   closed_account_in_v1                 its coach or student closed their account (plan, piece 8)
    #   coach_not_moved, student_not_moved, no_start_time, no_length
    #
    # Penalty points: only the ones v2 still counts (a coach's points reset 14 days after the last), one for
    # each lesson. Left out: no_longer_counted, coach_not_moved, not_a_coach_point; joined:
    # second_point_for_one_lesson.
    class PastLessons
      # What v1's refund_amount says on a cancelled lesson booked with credit => the note that counts it.
      CREDIT_TEXTS = { /\Ano credits\z/i => "cancelled_on_credit_no_credits", /hour|minute/i => "cancelled_on_credit_given_back",
                       /\A\z/ => "cancelled_on_credit_no_text", // => "cancelled_on_credit_other_text" }.freeze

      # A charge that went through for booking b.
      CHARGED = "EXISTS (SELECT 1 FROM payment_transactions p WHERE p.payable_type = 'Booking' AND p.payable_id = b.id " \
                "AND p.transaction_type = 'captured' AND p.status = 'succeeded')".freeze
      BOOKINGS = <<~SQL.freeze
        SELECT b.id, b.coach_id, b.student_id, b.status, b.sub_total::text AS sub_total, b.created_at, b.updated_at, b.start_at,
               b.cancelled_at, b.cancelled_user_id, b.cancellation_reason_id, b.wait_refund, c.user_id AS coach_user, s.user_id AS student_user,
               coalesce(b.due_to_weather, false) OR coalesce(cr.due_to_weather, false) OR cr.reason_type = 'due_to_weather' AS weather,
               coalesce(cr.reason_type = 'failed_card', false) AS card_failed, coalesce(i.minutes, 0) AS minutes, loc.name AS place,
               coalesce(b.is_refund, false) AS refunded, btrim(coalesce(b.refund_amount, '')) AS refund_text, b.is_full_capture, b.payment_type <> 'card' AS by_credit,
               #{CHARGED} AS charged
        FROM bookings b
        LEFT JOIN coaches c ON c.id = b.coach_id
        LEFT JOIN students s ON s.id = b.student_id
        LEFT JOIN cancellation_reasons cr ON cr.id = b.cancellation_reason_id
        LEFT JOIN LATERAL (SELECT sum(duration_minutes)::integer AS minutes FROM booking_items WHERE booking_id = b.id) i ON true
        LEFT JOIN LATERAL (SELECT coalesce(nullif(btrim(address), ''), nullif(btrim(display_name), '')) AS name FROM locations
                           WHERE locationable_type = 'Booking' AND locationable_id = b.id ORDER BY created_at, id LIMIT 1) loc ON true
        WHERE b.lesson_package_id IS NULL AND b.deleted_at IS NULL
        ORDER BY b.start_at, b.id
      SQL
      DEMERITS = "SELECT id, reason, owner_type, owner_id, resourceable_type, resourceable_id, created_at FROM demerits ORDER BY created_at, id".freeze
      LEFT_OUT = { "booked" => "unpaid_checkout", "refunded" => "refunded_by_hand", "waiting_for_confirmation" => "still_open_after_its_end",
                   "upcoming" => "still_open_after_its_end", "cancellation_pending" => "still_open_after_its_end" }.freeze
      POINT_REASONS = { "late_cancellation" => "cancelled_within_24_hours" }.freeze

      def call(report)
        @now = Time.current
        @tennis = Sport.where("lower(name) = 'tennis'").pick(:id)
        @profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        @learners = V1Import.where(v1_table: "students", v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        @payers = Learner.where(id: @learners.values.uniq).pluck(:id, :user_id).to_h
        @coaches = CoachProfile.where(id: @profiles.values).index_by(&:id)
        @users = V1Import.where(v1_table: "users", v2_table: "users").pluck(:v1_id, :v2_id).to_h
        @closed = V1Import.where(v1_table: "users", skip_reason: "closed_in_v1").pluck(:v1_id).to_set
        @rates = CoachSport.where(coach_profile_id: @profiles.values, sport_id: @tennis).pluck(:coach_profile_id, :hourly_rate_cents).to_h
        @window = Source.rows(WeeklyLessons::LATE_POLICY).first&.dig("value").to_s[/\A\d+\z/]&.to_i || 24
        @notes = Hash.new(0)
        @records = []

        lessons = lessons(report)
        points(report, lessons)
        @records.each_slice(1000) { V1Import.insert_all!(_1) }
      end

      private

      def lessons(report)
        taken = V1Import.where(v1_table: "bookings").pluck(:v1_id).to_set
        bookings = Source.rows(BOOKINGS).reject { taken.include?(_1["id"]) }
        bookings.each { |row| %w[start_at cancelled_at created_at updated_at].each { row[_1] = utc(row[_1]) } }
        skipped = bookings.to_h { [ _1["id"], left_out(_1) ] }.compact
        kept = bookings.reject { skipped.key?(_1["id"]) }
        lessons = kept.to_h { [ _1["id"], lesson(_1) ] }
        attach_weeks(lessons)
        cancelled = kept.select { _1["status"] == "cancelled" }
        count_cancelled(cancelled)
        cancellations = cancelled.map { cancellation(_1, lessons[_1["id"]]) }
        Lesson.insert_all!(lessons.values) if lessons.any?
        Cancellation.insert_all!(cancellations) if cancellations.any?
        events = lessons.values.map { event(_1[:id], "made", _1[:created_at], _1[:payer_id], status: "confirmed", created_via: _1[:created_via]) } +
                 cancellations.map { event(_1[:lesson_id], LessonEvent::CANCELLATION_KINDS.fetch(_1[:reason], "cancelled"), _1[:cancelled_at], _1[:cancelled_by_id], reason: _1[:reason]) }
        LessonEvent.insert_all!(events) if events.any?

        @notes["waiting_for_a_refund_in_v1"] += bookings.count { truthy?(_1["wait_refund"]) }
        record("bookings", lessons.transform_values { _1[:id] }, skipped, v2_table: "lessons")
        report.add("past bookings", in_v1: bookings.size, written: lessons.size, skipped: skipped.values.tally, notes: @notes.reject { |_, n| n.zero? })
        lessons
      end

      def left_out(row)
        if LEFT_OUT.key?(row["status"]) then LEFT_OUT[row["status"]]
        elsif !@profiles.key?(row["coach_id"]) then @closed.include?(row["coach_user"]) ? "closed_account_in_v1" : "coach_not_moved"
        elsif !@learners.key?(row["student_id"]) then @closed.include?(row["student_user"]) ? "closed_account_in_v1" : "student_not_moved"
        elsif row["start_at"].nil? then "no_start_time"
        elsif !row["minutes"].to_i.positive? then "no_length"
        end
      end

      def lesson(row)
        coach = @coaches[@profiles[row["coach_id"]]]
        learner = @learners[row["student_id"]]
        cents = (BigDecimal(row["sub_total"].to_s) * 100 * 60 / row["minutes"].to_i).round
        { id: SecureRandom.uuid, coach_profile_id: coach.id, sport_id: @tennis, learner_id: learner, payer_id: @payers[learner],
          starts_at: row["start_at"], ends_at: row["start_at"] + row["minutes"].to_i.minutes, status: row["status"], created_via: "student_booking",
          rate_cents: cents.positive? ? cents : @rates[coach.id].to_i, **coach.booked_settings, cancellation_window_hours: @window,
          cancellation_night_before_minute: nil, location_name: row["place"], court_booker: "student", recurring_series_id: nil,
          series_usual_starts_at: nil, original_starts_at: nil, times_rescheduled: 0, reserved_credit_minutes: credit_minutes(row),
          # As UpcomingLessons: the fee by when it was booked in the old app.
          paid_in_old_app: paid(row), fee_id: Fees.at(row["created_at"]).id, created_at: row["created_at"], updated_at: @now }
      end

      def paid(row)
        if truthy?(row["refunded"]) || truthy?(row["wait_refund"]) then nil
        elsif truthy?(row["charged"]) then true
        elsif row["status"] == "completed" then truthy?(row["by_credit"])
        elsif truthy?(row["by_credit"]) && credit_text(row) == "cancelled_on_credit_no_credits" then true
        end
      end

      # The credit the lesson says it used, or got back when it was cancelled ("1 credit used", with no balance, as v1 kept
      # none; Joshua, 23 Dec 2026). Shown only: with no credit rows it takes nothing and gives nothing back. A lesson v1
      # charged a card for, or whose text gives back another length than its own, says nothing of credit.
      def credit_minutes(row)
        return 0 if !truthy?(row["by_credit"]) || truthy?(row["charged"])

        minutes = row["minutes"].to_i
        paid(row) || (row["status"] == "cancelled" && given_back(row["refund_text"]) == minutes) ? minutes : 0
      end

      # "1 hour and 30 minutes" => 90.
      def given_back(text) = text[/(\d+) hour/i, 1].to_i * 60 + text[/(\d+) minute/i, 1].to_i

      def credit_text(row) = CREDIT_TEXTS.find { |text, _| text.match?(row["refund_text"]) }.last

      # Counts of what paid read, so a rehearsal shows them.
      def count_cancelled(rows)
        rows.each do |row|
          @notes[credit_text(row)] += 1 if truthy?(row["by_credit"])
          @notes["full_charge_flag_with_no_charge"] += 1 if truthy?(row["is_full_capture"]) && !truthy?(row["charged"])
        end
      end

      def cancelled_at(row) = row["cancelled_at"] || row["updated_at"]
      def late?(row) = cancelled_at(row) > row["start_at"] - @window.hours
      def by_student?(row) = row["cancelled_user_id"].present? && row["cancelled_user_id"] == row["student_user"]

      # Ties a week to its moved series, as piece 7 does, leaving alone the weeks that step already placed. A
      # series still waiting for the coach has no past week: tied to its first date to come, an old cancelled
      # booking would make v2 skip that week once the coach accepts (WeeklyLessons, ASKED_AGAIN_DAYS).
      # shortcut: a past weekly booking with no v1 record of its week (fault 4) comes in alone, upgrade if a History groups by series.
      def attach_weeks(lessons)
        series_of = V1Import.where(v1_table: "recurring_lessons", v2_table: "recurring_series").pluck(:v1_id, :v2_id).to_h
        series = RecurringSeries.where(id: series_of.values).where.not(status: "waiting_for_coach").index_by(&:id)
        claimed = Lesson.where.not(recurring_series_id: nil).pluck(:recurring_series_id, :series_usual_starts_at).to_set
        items = Source.rows(UpcomingLessons::ITEMS).each { _1["created_at"] = utc(_1["created_at"]) }.group_by { _1["recurring_lesson_id"] }
        weeks = items.flat_map do |v1_series, list|
          one = series[series_of[v1_series]]
          next [] unless one

          list.each_with_index.filter_map do |item, index|
            [ item["booking_id"], one, index.zero? ? one.first_starts_at : UpcomingLessons.usual_after(one, item["created_at"]) ] if lessons.key?(item["booking_id"])
          end
        end
        weeks.sort_by { lessons[_1.first][:starts_at] }.each do |booking_id, one, usual|
          next @notes["week_already_taken"] += 1 unless claimed.add?([ one.id, usual ])

          lesson = lessons[booking_id]
          lesson.merge!(recurring_series_id: one.id, series_usual_starts_at: usual, created_via: "series")
          lesson.merge!(original_starts_at: usual, times_rescheduled: 1) unless UpcomingLessons.same_week_time?(lesson[:starts_at], usual)
        end
      end

      def cancellation(row, lesson)
        by_coach = row["cancelled_user_id"].present? && row["cancelled_user_id"] == row["coach_user"]
        late = late?(row) && (by_coach || lesson[:paid_in_old_app] == true)
        reason, inside_window, note =
          if truthy?(row["card_failed"]) then [ "student", false, "The card failed in the old app." ]
          elsif truthy?(row["weather"]) then [ by_student?(row) ? "student" : "coach", late, "Weather (cancelled in the old app)." ]
          elsif by_coach && row["cancellation_reason_id"].nil? then [ "no_answer_from_coach", false, nil ]
          elsif by_coach then [ "coach", late, nil ]
          elsif by_student?(row) then [ "student", late, nil ]
          else [ "coach", false, "Cancelled by HiCoach in the old app." ]
          end
        @notes["cancelled_#{reason}"] += 1
        { lesson_id: lesson[:id], cancelled_by_id: @users[row["cancelled_user_id"]], reason:, inside_window:, note:, cancelled_at: cancelled_at(row), created_at: @now, updated_at: @now }
      end

      def event(lesson_id, kind, at, user_id, **data)
        { lesson_id:, user_id:, kind:, at:, data:, created_at: @now, updated_at: @now }
      end

      # Only the points v2 still counts: from a coach's latest point back, while each is within 14 days of the next.
      def points(report, lessons)
        demerits = Source.rows(DEMERITS).each { _1["created_at"] = utc(_1["created_at"]) }
        counted = demerits.select { _1["owner_type"] == "Coach" && @profiles.key?(_1["owner_id"]) }.group_by { _1["owner_id"] }.values.flat_map do |list|
          later = @now
          list.reverse.take_while { |point| (later - point["created_at"] <= PenaltyPoint::RESET_AFTER).tap { later = point["created_at"] } }
        end.to_set { _1["id"] }
        with_lesson = {}
        same = {}
        joined = Hash.new(0)
        written = {}
        skipped = demerits.to_h do |row|
          lesson_id = lessons.dig(row["resourceable_id"], :id) if row["resourceable_type"] == "Booking"
          reason = if row["owner_type"] != "Coach" then "not_a_coach_point"
          elsif !@profiles.key?(row["owner_id"]) then "coach_not_moved"
          elsif !counted.include?(row["id"]) then "no_longer_counted"
          end
          next [ row["id"], reason ] if reason
          if lesson_id && with_lesson.key?(lesson_id)
            joined["second_point_for_one_lesson"] += 1
            next [ row["id"], (same[row["id"]] = with_lesson[lesson_id]) && nil ]
          end

          # A staff point is for no lesson in v2 (PenaltyPoint), even where v1 tied one to a booking.
          reason = (POINT_REASONS[row["reason"]] if lesson_id) || "added_by_staff"
          written[row["id"]] = { id: (with_lesson[lesson_id || row["id"]] = SecureRandom.uuid), coach_profile_id: @profiles[row["owner_id"]],
                                 lesson_id: (lesson_id unless reason == "added_by_staff"), given_at: row["created_at"], reason:,
                                 note: "From the old app.", created_at: @now, updated_at: @now }
          [ row["id"], nil ]
        end.compact
        PenaltyPoint.insert_all!(written.values) if written.any?
        record("demerits", written.transform_values { _1[:id] }.merge(same), skipped, v2_table: "penalty_points")
        report.add("demerits", in_v1: demerits.size, written: written.size, skipped: skipped.values.tally, joined: joined)
      end

      def record(v1_table, written, skipped, v2_table:)
        @records.concat(written.map { |v1_id, v2_id| { v1_table:, v1_id:, v2_table:, v2_id:, skip_reason: nil, created_at: @now } })
        @records.concat(skipped.map { |v1_id, reason| { v1_table:, v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, created_at: @now } })
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      # v1 keeps UTC times with no zone; the read hands them over as text.
      def utc(text) = text && ActiveSupport::TimeZone["UTC"].parse(text.to_s).in_time_zone
    end
  end
end
