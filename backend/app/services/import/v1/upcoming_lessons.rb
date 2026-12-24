module Import
  module V1
    # Upcoming lessons, single and weekly (docs/superpowers/plans/2026-12-12-v1-import.md, piece 7;
    # docs/migration/v1-findings.md, section 3, "Lessons", section 4, steps 5 to 7, and the credit rule's
    # steps 2, 4, 5 and 7). Runs after Credit and WeeklyLessons.
    #
    # Each v1 booking that is still open (waiting for the coach, or upcoming) and ends after the run becomes a
    # lesson: waiting_for_coach or confirmed, its length the sum of its items, its rate worked out from its
    # price (nothing for a card lesson v1 priced at nothing, which stays free: M216; the coach's rate now for a credit
    # lesson, which v1 keeps no price for), v1's one cancellation window, the booking's
    # own address. v1 takes a card lesson's money 30 minutes after it starts, so a card lesson is charged by v2 at its
    # end, as every v2 lesson is. One v1 has taken the money for already, such as a lesson under way at the move, says so
    # (paid_in_old_app, read as PastLessons reads it), and v2 uses no credit and no card for it.
    #
    # A credit lesson reserves exactly its own length (credit rule, step 4), and that much is added to the
    # pair's moved credit, since v1 had already taken it from the wallet (step 2). A pair whose wallet piece 5
    # left out as empty gets a batch for the reserved minutes, with the wallet's expiry. Then the credit
    # check: for every moved batch, the credit left in v2 equals v1's hours left times 60. If not, the run
    # stops (CreditCheckFailed).
    #
    # A week of a weekly lesson joins its series with the exact usual start v2 works out (step 6): the first
    # booking in the week of v1's first lesson, a later one in the first week after v1 made it. A booking
    # v1 tied to no weekly lesson joins one with the same coach, student, Singapore weekday and time (fault
    # 4). One more than 30 minutes from its usual start, or on another day, was moved. A second booking in
    # one week comes in as a single lesson. A week between now and v1's next week with no booking is one v1
    # could not book: it is skipped (step 7; findings 9.10, "coach_choice"). Cancelled weeks come with the
    # past lessons (piece 8).
    #
    # Left out, with the reason code the report counts:
    #   coach_not_moved, student_not_moved, account_switched_off (plan, piece 7), coach_has_no_rate
    #   no_start_time, no_length                       v1 kept no time to book it at
    #   cancellation_pending_in_v1, hot_slot_open,     settled by hand before cutover (findings 9.19)
    #   weather_request_open
    #   credit_lesson_with_no_usable_wallet            its wallet expired or has no expiry: a person decides
    class UpcomingLessons
      class CreditCheckFailed < StandardError; end

      BOOKINGS = <<~SQL.freeze
        SELECT b.id, b.coach_id, b.student_id, b.status, b.payment_type, b.sub_total::text AS sub_total, b.weekly_repeat, b.created_at,
               b.start_at, coalesce(i.minutes, 0) AS minutes, coalesce(i.hot, false) AS hot, loc.name AS place,
               EXISTS (SELECT 1 FROM cancellation_requests r WHERE r.cancellable_type = 'Booking' AND r.cancellable_id = b.id AND r.status = 'pending') AS weather,
               b.payment_type = 'card' AND NOT (coalesce(b.is_refund, false) OR coalesce(b.wait_refund, false)) AND #{PastLessons::CHARGED} AS charged
        FROM bookings b
        LEFT JOIN LATERAL (SELECT sum(duration_minutes)::integer AS minutes, bool_or(bookable_type = 'HotSlot') AS hot
                           FROM booking_items WHERE booking_id = b.id) i ON true
        LEFT JOIN LATERAL (SELECT coalesce(nullif(btrim(address), ''), nullif(btrim(display_name), '')) AS name FROM locations
                           WHERE locationable_type = 'Booking' AND locationable_id = b.id ORDER BY created_at, id LIMIT 1) loc ON true
        WHERE b.lesson_package_id IS NULL AND b.deleted_at IS NULL AND b.status IN ('waiting_for_confirmation', 'upcoming', 'cancellation_pending')
        ORDER BY b.start_at, b.id
      SQL
      ITEMS = "SELECT booking_id, recurring_lesson_id, created_at FROM recurring_lesson_items ORDER BY recurring_lesson_id, created_at, id".freeze
      NEXT_WEEKS = "SELECT id, coach_id, student_id, next_time FROM recurring_lessons".freeze
      STATUSES = { "waiting_for_confirmation" => "waiting_for_coach", "upcoming" => "confirmed" }.freeze
      # A week starting this close to its usual start, on the same day, is the usual week (findings, section 4, step 2e).
      SAME_TIME = 30.minutes

      # The first usual start after the time v1 booked the week (v1 books each week 32 to 56 hours ahead). PastLessons uses it too.
      def self.usual_after(series, booked_at)
        day = booked_at.in_time_zone.to_date
        usual = (day + ((series.weekday - day.cwday) % 7)).in_time_zone + series.start_minute.minutes
        usual > booked_at ? usual : usual + 7.days
      end

      def self.same_week_time?(starts_at, usual) = starts_at.in_time_zone.to_date == usual.to_date && (starts_at - usual).abs <= SAME_TIME

      def call(report)
        @now = Time.current
        @tennis = Sport.where("lower(name) = 'tennis'").pick(:id)
        @profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h
        @learners = V1Import.where(v1_table: "students", v2_table: "learners").pluck(:v1_id, :v2_id).to_h
        @payers = Learner.where(id: @learners.values.uniq).pluck(:id, :user_id).to_h
        @coaches = CoachProfile.where(id: @profiles.values).index_by(&:id)
        @off = User.where(id: @payers.values + @coaches.values.map(&:user_id)).merge(Identity::Access.shut).pluck(:id).to_set
        @rates = CoachSport.where(coach_profile_id: @profiles.values, sport_id: @tennis).pluck(:coach_profile_id, :hourly_rate_cents).to_h
        @window = Source.rows(WeeklyLessons::LATE_POLICY).first&.dig("value").to_s[/\A\d+\z/]&.to_i || 24
        @series_of = V1Import.where(v1_table: "recurring_lessons", v2_table: "recurring_series").pluck(:v1_id, :v2_id).to_h
        @series = RecurringSeries.where(id: @series_of.values).index_by(&:id)
        @notes = Hash.new(0)

        bookings = Source.rows(BOOKINGS).each { _1["start_at"] = utc(_1["start_at"]) }
                         .reject { _1["start_at"] && _1["minutes"].to_i.positive? && ends_at(_1) <= @now }
        @wallets = Source.rows(Credit::WALLETS)
        @batches = CreditBatch.where(source: "moved", sport_id: @tennis).to_h { [ [ _1.coach_profile_id, _1.payer_id ], _1 ] }
        skipped = bookings.to_h { [ _1["id"], left_out(_1) ] }.compact
        lessons = bookings.reject { skipped.key?(_1["id"]) }.to_h { [ _1["id"], lesson(_1) ] }
        attach_weeks(lessons, bookings)
        Lesson.insert_all!(lessons.values) if lessons.any?
        LessonEvent.insert_all!(lessons.values.map { { lesson_id: _1[:id], user_id: _1[:payer_id], kind: "made", at: _1[:created_at],
                                                       data: { status: _1[:status], created_via: _1[:created_via] }, created_at: @now, updated_at: @now } }) if lessons.any?
        reserve(lessons.values.select { _1[:reserved_credit_minutes].positive? })
        skip_weeks(lessons.values)
        check_credit

        # booked_for: which lessons came as booked, and for when (Payments::CardGrace.paid_at_once).
        records = lessons.map { |v1_id, row| { v1_table: "bookings", v1_id:, v2_table: "lessons", v2_id: row[:id], skip_reason: nil,
                                               booked_for: (row[:starts_at] if row[:status] == "confirmed"), created_at: @now } } +
                  skipped.map { |v1_id, reason| { v1_table: "bookings", v1_id:, v2_table: nil, v2_id: nil, skip_reason: reason, booked_for: nil, created_at: @now } }
        V1Import.insert_all!(records) if records.any?
        report.add("upcoming bookings", in_v1: bookings.size, written: lessons.size, skipped: skipped.values.tally, notes: @notes.dup)
      end

      private

      def ends_at(row) = row["start_at"] + row["minutes"].to_i.minutes

      def coach_for(row) = @coaches[@profiles[row["coach_id"]]]

      def left_out(row)
        coach = coach_for(row)
        learner = @learners[row["student_id"]]
        if coach.nil? then "coach_not_moved"
        elsif learner.nil? then "student_not_moved"
        elsif @off.include?(coach.user_id) || @off.include?(@payers[learner]) then "account_switched_off"
        elsif row["start_at"].nil? then "no_start_time"
        elsif !row["minutes"].to_i.positive? then "no_length"
        elsif row["status"] == "cancellation_pending" then "cancellation_pending_in_v1"
        elsif truthy?(row["hot"]) then "hot_slot_open"
        elsif truthy?(row["weather"]) then "weather_request_open"
        elsif rate(row, coach).nil? then "coach_has_no_rate"
        elsif credit?(row) && !batch_for(coach.id, @payers[learner], row) then "credit_lesson_with_no_usable_wallet"
        end
      end

      def credit?(row) = row["payment_type"].to_s != "card"

      def free?(row) = !credit?(row) && BigDecimal(row["sub_total"].to_s).zero?

      # The hourly rate v1's price works out to: S$0 for a card lesson v1 priced at nothing. A credit lesson has no price in
      # v1, and gets the coach's rate now. So does a price below zero, which can't be right.
      def rate(row, coach)
        cents = (BigDecimal(row["sub_total"].to_s) * 100 * 60 / row["minutes"].to_i).round
        cents.positive? || free?(row) ? cents : @rates[coach.id]
      end

      # The pair's moved batch, or one made for a wallet piece 5 left out as empty; nil where v1's wallet has
      # expired, has no expiry or is missing.
      def batch_for(coach_id, payer_id, row)
        @batches[[ coach_id, payer_id ]] ||= empty_wallet_batch(coach_id, payer_id, row)
      end

      def empty_wallet_batch(coach_id, payer_id, row)
        wallets = @wallets.select { _1["coach_id"] == row["coach_id"] && @payers[@learners[_1["student_id"]]] == payer_id && _1["expires_on"] }
        expires_on = wallets.map { Date.iso8601(_1["expires_on"]) }.max
        return if expires_on.nil? || expires_on < @now.to_date

        @notes["credit_batch_made_for_a_lesson"] += 1
        CreditBatch.new(id: SecureRandom.uuid, payer_id:, coach_profile_id: coach_id, sport_id: @tennis, source: "moved", minutes: 0,
                        expires_on:, added_at: utc(wallets.map { _1["updated_at"] }.max), created_at: @now, updated_at: @now)
      end

      def lesson(row)
        coach = coach_for(row)
        learner = @learners[row["student_id"]]
        @notes["paid_in_old_app"] += 1 if truthy?(row["charged"])
        # Moved in v1 to a later time after the charge (findings, bookings): its money is still v1's to give back if it is cancelled.
        @notes["paid_in_old_app_and_not_started"] += 1 if truthy?(row["charged"]) && row["start_at"] > @now
        @notes[free?(row) ? "free_in_old_app" : "rate_from_coach"] += 1 unless BigDecimal(row["sub_total"].to_s).positive?
        { id: SecureRandom.uuid, coach_profile_id: coach.id, sport_id: @tennis, learner_id: learner, payer_id: @payers[learner],
          starts_at: row["start_at"], ends_at: ends_at(row), status: STATUSES.fetch(row["status"]), created_via: "student_booking",
          rate_cents: rate(row, coach), **coach.booked_settings, cancellation_window_hours: @window, cancellation_night_before_minute: nil,
          location_name: row["place"], court_booker: "student", recurring_series_id: nil, series_usual_starts_at: nil,
          paid_in_old_app: (true if truthy?(row["charged"])), original_starts_at: nil, times_rescheduled: 0, reserved_credit_minutes: credit?(row) ? row["minutes"].to_i : 0,
          # HiCoach's fee by when it was booked in the old app: the first fee starts before all of v1 (HasFee).
          # shortcut: one small query a lesson; read the fees once if the import is slow.
          fee_id: Fees.at(utc(row["created_at"])).id, created_at: row["created_at"], updated_at: @now }
      end

      # Ties each week to its series and its usual start (findings, section 4, steps 5 and 6).
      def attach_weeks(lessons, bookings)
        items = Source.rows(ITEMS).each { _1["created_at"] = utc(_1["created_at"]) }.group_by { _1["recurring_lesson_id"] }
        claimed = Set.new
        weeks = items.flat_map do |v1_series, list|
          series = @series[@series_of[v1_series]]
          next [] unless series

          list.each_with_index.filter_map do |item, index|
            usual = index.zero? ? series.first_starts_at : usual_after(series, item["created_at"])
            [ item["booking_id"], series, usual ] if lessons.key?(item["booking_id"])
          end
        end
        tied = items.values.flatten.to_set { _1["booking_id"] }
        bookings.each do |row|
          next unless lessons.key?(row["id"]) && truthy?(row["weekly_repeat"]) && !tied.include?(row["id"])

          series = matching_series(row)
          next unless series

          @notes["weekly_booking_with_no_v1_record"] += 1
          weeks << [ row["id"], series, row["start_at"].in_time_zone.to_date.in_time_zone + series.start_minute.minutes ]
        end

        weeks.sort_by { lessons[_1.first][:starts_at] }.each do |booking_id, series, usual|
          next @notes["second_booking_in_one_week"] += 1 unless claimed.add?([ series.id, usual ])

          lesson = lessons[booking_id]
          lesson.merge!(recurring_series_id: series.id, series_usual_starts_at: usual, created_via: "series")
          lesson.merge!(original_starts_at: usual, times_rescheduled: 1) unless same_week_time?(lesson[:starts_at], usual)
        end
      end

      def usual_after(series, booked_at) = self.class.usual_after(series, booked_at)

      def same_week_time?(starts_at, usual) = self.class.same_week_time?(starts_at, usual)

      # The series of the same coach and student whose weekday and time the booking keeps.
      def matching_series(row)
        local = row["start_at"].in_time_zone
        @series_of.filter_map do |v1_id, v2_id|
          v1 = next_weeks[v1_id]
          next unless v1["coach_id"] == row["coach_id"] && v1["student_id"] == row["student_id"]

          series = @series[v2_id]
          series if same_week_time?(local, local.to_date.in_time_zone + series.start_minute.minutes) && local.to_date.cwday == series.weekday
        end.first
      end

      def reserve(lessons)
        uses = lessons.map do |lesson|
          batch = @batches.fetch([ lesson[:coach_profile_id], lesson[:payer_id] ])
          batch.minutes += lesson[:reserved_credit_minutes]
          { credit_batch_id: batch.id, lesson_id: lesson[:id], minutes: lesson[:reserved_credit_minutes], status: "reserved", created_at: @now, updated_at: @now }
        end
        fresh, known = @batches.values.compact.select { _1.minutes_changed? || _1.new_record? }.partition(&:new_record?)
        CreditBatch.insert_all!(fresh.map { _1.attributes.compact }) if fresh.any?
        known.each { CreditBatch.where(id: _1.id).update_all(minutes: _1.minutes, updated_at: @now) }
        CreditUse.insert_all!(uses) if uses.any?
      end

      # Weeks from now to v1's next week with no lesson: v1 tried and could not book them (findings 9.10).
      def skip_weeks(lessons)
        taken = lessons.filter_map { [ _1[:recurring_series_id], _1[:series_usual_starts_at] ] if _1[:recurring_series_id] }.to_set
        rows = @series_of.flat_map do |v1_id, v2_id|
          series = @series[v2_id]
          next [] unless series&.status == "active"

          Series::Occurrences.new(series).between(@now, next_weeks[v1_id]["next_time"] || @now).filter_map do |week|
            next if taken.include?([ series.id, week.usual_starts_at ])

            { recurring_series_id: series.id, usual_starts_at: week.usual_starts_at, status: "skipped", reason: "coach_choice", created_at: @now, updated_at: @now }
          end
        end
        SeriesWeek.insert_all!(rows) if rows.any?
        @notes["weeks_v1_could_not_book"] += rows.size if rows.any?
      end

      # For every moved batch, the credit left in v2 is v1's hours left times 60 (credit rule, step 7).
      def check_credit
        expected = Hash.new(0)
        moved = V1Import.where(v1_table: "wallets", v2_table: "credit_batches").pluck(:v1_id, :v2_id).to_h
        @wallets.each { expected[moved[_1["id"]]] += _1["minutes"].to_i if moved.key?(_1["id"]) }
        reserved = CreditUse.where(status: "reserved").group(:credit_batch_id).sum(:minutes)
        # Only people from v1: the store reviewers' sample student holds moved credit too, when it was made before the import.
        CreditBatch.where(source: "moved", payer_id: @payers.values).pluck(:id, :minutes).each do |id, minutes|
          raise CreditCheckFailed, "a moved student's credit left differs from v1's" unless minutes - reserved.fetch(id, 0) == expected[id]
        end
      end

      def truthy?(value) = [ true, "t", "true" ].include?(value)

      # v1 keeps UTC times with no zone; the read hands them over as text.
      def utc(text) = text && ActiveSupport::TimeZone["UTC"].parse(text.to_s).in_time_zone

      def next_weeks = @next_weeks ||= Source.rows(NEXT_WEEKS).to_h { [ _1["id"], _1.merge("next_time" => utc(_1["next_time"])) ] }
    end
  end
end
