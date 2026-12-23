module Import
  module V1
    # The numbers of the go or no-go check (docs/superpowers/plans/2026-12-12-v1-import.md, piece 13;
    # docs/migration/v1-findings.md, section 4, step 11). Run after the import and the fill forward, with
    # v2's job workers still off. It reads the copy of v1 and v2, writes nothing, and prints counts and
    # v2 coach ids only, never a name or an address.
    #
    # Each line passes or fails:
    #   - every booking v1 holds for the next 4 weeks is a lesson in v2 with the same coach and start, or
    #     was left out for a reason the import recorded
    #   - every week of the next 4 of a moved weekly lesson is a lesson or a skipped week
    #   - no moved weekly lesson has two lessons on one Singapore date
    #   - every week attached to a moved weekly lesson is one v2 recognises (its usual start)
    #   - no moved credit has more reserved or used than it holds (the import itself stops unless every
    #     balance equals v1's)
    #   - every experience text and package bullet point v1 holds was moved, or left out for a reason the import
    #     recorded, and each moved text is in its coach's bio, whole
    #   - v1 owes no refund (wait_refund: settled in v1 before cutover night)
    # Under the bookings, the reasons of those left out. After the lines come notes that fail nothing: what the import left
    # for a person to settle by hand, the coaches with other hours on a date to come (ChangedHours), and the credit it
    # left behind.
    #
    # The other lines of the go or no-go check (signing in, a test card, a test payout) are done by a
    # person and are not here.
    class Checks
      class NothingImported < StandardError; end

      Result = Data.define(:lines, :failed) do
        def go? = failed.zero?

        def to_s
          [ "v1 import check: v2 against the copy of v1. Nothing was written.", *lines,
            go? ? "Every number passes." : "NO-GO: #{failed} #{'check'.pluralize(failed)} failed." ].join("\n")
        end
      end

      BOOKINGS = <<~SQL.freeze
        SELECT id, coach_id, start_at FROM bookings
        WHERE lesson_package_id IS NULL AND deleted_at IS NULL AND status IN ('waiting_for_confirmation', 'upcoming', 'cancellation_pending')
      SQL
      REFUNDS_OWED = "SELECT count(*) AS n FROM bookings WHERE wait_refund AND deleted_at IS NULL".freeze
      # Left out by the import for a person to settle (findings 9.19; plan, pieces 7 and 8).
      BY_HAND = %w[cancellation_pending_in_v1 hot_slot_open weather_request_open still_open_after_its_end credit_lesson_with_no_usable_wallet].freeze

      def self.call(now: Time.current)
        raise NothingImported, "v2 holds no import from v1, so there is nothing to check." unless V1Import.exists?

        Run.without_sql_log { new(now).call }
      end

      def initialize(now)
        @now = now
        @until = (now.in_time_zone.to_date + Series::Extend::AHEAD_DAYS).in_time_zone
        @lines = []
        @failed = 0
      end

      def call
        bookings
        weeks
        one_lesson_a_day
        usual_starts
        credit
        coach_texts
        refunds_owed
        notes
        Result.new(lines: @lines, failed: @failed)
      end

      private

      def line(passed, text, coaches = [])
        @failed += 1 unless passed
        @lines << "#{passed ? 'ok' : 'NO'}  #{text}"
        @lines << "    v2 coach ids: #{coaches.uniq.sort.join(', ')}" if coaches.any?
      end

      def bookings
        rows = Source.rows(BOOKINGS).each { _1["start_at"] = _1["start_at"] && ActiveSupport::TimeZone["UTC"].parse(_1["start_at"].to_s) }
        rows = rows.select { _1["start_at"] && _1["start_at"] >= @now && _1["start_at"] < @until }
        records = V1Import.where(v1_table: "bookings", v2_table: [ nil, "lessons" ], v1_id: rows.map { _1["id"] }).index_by(&:v1_id)
        lessons = Lesson.where(id: records.values.filter_map(&:v2_id)).index_by(&:id)
        profiles = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles").pluck(:v1_id, :v2_id).to_h

        outcomes = rows.group_by do |row|
          record = records[row["id"]]
          lesson = record && lessons[record.v2_id]
          if record.nil? then :missing
          elsif record.skip_reason then :left_out
          elsif lesson && lesson.starts_at == row["start_at"] && lesson.coach_profile_id == profiles[row["coach_id"]] && Lesson::OPEN_STATUSES.include?(lesson.status) then :same
          else :differs
          end
        end
        bad = outcomes.values_at(:missing, :differs).compact.flatten
        line bad.empty?, "v1's bookings for the next 4 weeks: #{rows.size} in v1, #{outcomes[:same].to_a.size} the same in v2, " \
                         "#{outcomes[:left_out].to_a.size} left out with a reason, #{outcomes[:differs].to_a.size} different in v2, " \
                         "#{outcomes[:missing].to_a.size} not accounted for", bad.map { profiles[_1["coach_id"]] || "not moved" }
        coaches = rows.map { _1["coach_id"] }.uniq
        @lines << "    coaches with bookings in v1: #{coaches.size}, of them all accounted for: #{(coaches - bad.map { _1['coach_id'] }).size}"
        reasons = outcomes[:left_out].to_a.map { records[_1["id"]].skip_reason }.tally
        @lines << "    left out: #{reasons.sort.map { |reason, count| "#{reason} #{count}" }.join(', ')}" if reasons.any?
      end

      def weeks
        counts = Hash.new(0)
        bad = []
        moved_series.where(status: "active").includes(:series_periods, :series_weeks).find_each do |series|
          occurrences = Series::Occurrences.new(series)
          coming = occurrences.between(@now, @until)
          made = occurrences.lessons_for(coming)
          coming.each do |week|
            kind = if week.status == "skipped" then :skipped
            elsif made.key?(week.usual_starts_at) then :lesson
            else :neither
            end
            counts[kind] += 1
            bad << series.coach_profile_id if kind == :neither
          end
        end
        line bad.empty?, "weeks of moved weekly lessons in the next 4 weeks: #{counts[:lesson]} with a lesson, #{counts[:skipped]} skipped, " \
                         "#{counts[:neither]} with neither (run v1:fill_forward)", bad
      end

      def one_lesson_a_day
        doubled = Lesson.where(recurring_series_id: moved_series.select(:id)).where.not(status: %w[cancelled declined])
                        .group(:recurring_series_id, Arel.sql("(starts_at AT TIME ZONE 'UTC' AT TIME ZONE 'Asia/Singapore')::date"))
                        .having("count(*) > 1").count.keys.map(&:first)
        line doubled.empty?, "moved weekly lessons with two lessons on one date: #{doubled.uniq.size}",
             RecurringSeries.where(id: doubled).pluck(:coach_profile_id)
      end

      def usual_starts
        attached = Lesson.where(recurring_series_id: moved_series.select(:id)).where.not(series_usual_starts_at: nil)
        by_series = attached.pluck(:recurring_series_id, :series_usual_starts_at).group_by(&:first)
        bad = []
        unknown = moved_series.where(id: by_series.keys).includes(:series_periods, :series_weeks).sum do |series|
          occurrences = Series::Occurrences.new(series)
          by_series[series.id].count { |_, usual| occurrences.for_usual(usual).nil? }.tap { bad << series.coach_profile_id if _1.positive? }
        end
        line unknown.zero?, "weeks attached to moved weekly lessons: #{attached.count}, of them not a week v2 recognises: #{unknown}", bad
      end

      def credit
        # Only people from v1, as in UpcomingLessons#check_credit: the store reviewers' sample student holds moved credit too.
        learners = V1Import.where(v1_table: "students", v2_table: "learners").select(:v2_id)
        batches = CreditBatch.where(source: "moved", payer_id: Learner.where(id: learners).select(:user_id))
        taken = CreditUse.where(credit_batch_id: batches.select(:id)).where.not(status: "returned").group(:credit_batch_id).sum(:minutes)
        over = batches.pluck(:id, :minutes, :coach_profile_id).select { |id, minutes, _| taken.fetch(id, 0) > minutes }
        line over.empty?, "moved credit: #{batches.count} balances, #{batches.sum(:minutes)} minutes, #{taken.values.sum} reserved or used, " \
                          "#{over.size} with more taken than they hold", over.map(&:last)
      end

      def coach_texts
        words = AboutCoaches.new.experience_words
        bios = CoachProfile.where(id: V1Import.where(v1_table: "experiences").select(:v2_id)).pluck(:id, :bio).to_h
        { "experiences" => "coaches' experience texts", "achievements" => "packages' bullet points" }.each do |table, name|
          in_v1 = Source.columns(table).any? ? Source.rows("SELECT count(*) AS n FROM #{table}").first["n"].to_i : 0
          moved, left_out = V1Import.where(v1_table: table).pluck(:v1_id, :v2_id).partition(&:last)
          gone = moved.reject { |v1_id, coach| words[v1_id].present? && bios[coach].to_s.include?(words[v1_id]) }
          unknown = in_v1 - moved.size - left_out.size
          line unknown.zero? && gone.empty?, "#{name}: #{in_v1} in v1, #{moved.size - gone.size} in the coach's bio in v2, #{left_out.size} left out with a reason, " \
                                             "#{gone.size} moved but not in the bio, #{unknown} not accounted for", gone.map(&:last)
        end
      end

      def refunds_owed
        owed = Source.rows(REFUNDS_OWED).first["n"].to_i
        line owed.zero?, "bookings v1 still owes a refund on: #{owed} (settle them in v1 before cutover night)"
      end

      def notes
        by_hand = V1Import.where(skip_reason: BY_HAND).group(:skip_reason).count
        by_hand.sort.each { |reason, count| @lines << "note  left out for a person to settle, #{reason}: #{count}" }
        aside = V1Import.where(v1_table: "recurring_lessons", v2_table: nil).group(:skip_reason).count
        aside.sort.each { |reason, count| @lines << "note  weekly lessons not moved, #{reason}: #{count}" }
        changed_hours
        credit_left_behind
        start_jobs_by
      end

      def changed_hours
        days = ChangedHours.lines(@now.in_time_zone.to_date)
        @lines << "note  dates to come on which a coach had other hours in v1 than v2 offers: #{days.size}"
        @lines.concat(days.map { "    #{_1}" })
      end

      # Credit v1 still shows somebody, which v2 doesn't: whoever it is may ask for it.
      def credit_left_behind
        CreditLeft.wallets.group_by { _1["reason"] }.sort.each do |reason, wallets|
          @lines << "note  credit in v1 that didn't move, #{reason}: #{wallets.size} #{'balance'.pluralize(wallets.size)}, #{wallets.sum { _1['minutes'].to_i }} minutes"
        end
      end

      # The lessons, not safe as Payments::CardGrace.paid_at_once is, that must have their hold within a day of the
      # import, and whose payer has a card to add. The first run of the holds job cancels each whose time for it is
      # past by then, with nobody asked, so the jobs must run well before the first of them is.
      def start_jobs_by
        need_card = Payments::CardGrace.without_card(@now)
        at_once = Payments::CardGrace.paid_at_once.ids
        @lines << "note  people with a lesson to come that needs a card, and no card: #{need_card.map(&:payer_id).uniq.size}, with #{need_card.size} such #{'lesson'.pluralize(need_card.size)}. " \
                  "#{Payments::CardGrace.never_asked(need_card).size} of them are never asked for one, as their first such lesson is more than 20 days after the import"
        due = need_card.reject { at_once.include?(_1.id) }.map { Payments::PlaceHold.deadline(_1) }.select { _1 <= V1Import.minimum(:created_at) + 24.hours }
        past, coming = due.partition { _1 <= @now }
        @lines << "note  lessons with no card that are cancelled with nobody asked: #{past.size} at the first run of the jobs, and #{coming.size} more " \
                  "in the day after the import if the jobs aren't running#{" well before #{Copy.day_time(coming.min)}" if coming.any?}"
      end

      def moved_series
        RecurringSeries.where(id: V1Import.where(v1_table: "recurring_lessons", v2_table: "recurring_series").select(:v2_id))
      end
    end
  end
end
