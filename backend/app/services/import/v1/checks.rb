module Import
  module V1
    # The numbers of the go or no-go check (docs/superpowers/plans/2026-12-12-v1-import.md, piece 13;
    # docs/migration/v1-findings.md, section 4, step 11). Run after the import and the fill forward, with
    # v2's job workers still off. It reads the copy of v1 and v2, writes nothing, and prints counts and
    # coach ids only, never a name or an address.
    #
    # Each line passes or fails:
    #   - every booking v1 holds for the next 4 weeks is a lesson in v2 with the same coach and start, or
    #     was left out for a reason the import recorded
    #   - every login and every lesson booked in v1, past ones too, is in v2 or was left out for a reason: a
    #     copy loaded after the import that knows more than the one imported fails here
    #   - every week of the next 4 of a moved weekly lesson is a lesson or a skipped week
    #   - no moved weekly lesson has two lessons on one Singapore date
    #   - every week attached to a moved weekly lesson is one v2 recognises (its usual start)
    #   - no moved credit has more reserved or used than it holds (the import itself stops unless every
    #     balance equals v1's)
    #   - every experience text and package bullet point v1 holds was moved, or left out for a reason the import
    #     recorded, and each moved text is in its coach's bio, whole
    #   - v1 owes no refund (wait_refund: settled in v1 before cutover night)
    # First come the four numbers to compare with the old app itself (Noted), which a person does.
    # Under the bookings, the reasons of those left out. After the lines come notes that fail nothing: what the import left
    # for a person to settle by hand, the coaches with other hours on a date to come (ChangedHours), the credit it left
    # behind, what v1 had taken for lessons it left behind, credit below zero, WhatsApp numbers to ask about, coaches with
    # two lessons at once, card lessons v1 had no price for, and the lessons whose money staff look at: under way at
    # the move, or with no telling whether v1 was paid (Joshua, 24 Dec 2026, M114 and M115), by id and price; and how many
    # finished lessons v1 was never paid for, with the total (Q90).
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
      # The import looks at neither a deleted booking nor the purchase of a package.
      EVERYTHING = { "users" => "SELECT id FROM users", "bookings" => "SELECT id FROM bookings WHERE lesson_package_id IS NULL AND deleted_at IS NULL" }.freeze
      REFUNDS_OWED = "SELECT count(*) AS n FROM bookings WHERE wait_refund AND deleted_at IS NULL".freeze
      BELOW_ZERO = "SELECT count(*) AS n, round(coalesce(-sum(available_credits), 0) * 60)::bigint AS minutes FROM wallets WHERE available_credits < 0".freeze
      NO_PRICE = "SELECT id FROM bookings WHERE payment_type = 'card' AND sub_total <= 0 AND deleted_at IS NULL".freeze
      # Moved lessons whose payment v1 doesn't tell, where PastLessons#paid says nothing: a refund, given or owed, or a cancelled credit
      # lesson whose text says neither "No Credits" nor what came back.
      CANT_TELL = <<~SQL.freeze
        SELECT id FROM bookings WHERE lesson_package_id IS NULL AND deleted_at IS NULL AND (is_refund OR wait_refund
          OR (status = 'cancelled' AND payment_type <> 'card' AND btrim(coalesce(refund_amount, '')) !~* '^no credits$|hour|minute'))
      SQL
      # What v1 asked for each finished lesson, and whether a payment for it failed.
      FINISHED = <<~SQL.freeze
        SELECT id, greatest(round(coalesce(sub_total, 0) * 100), 0)::bigint AS cents,
               EXISTS (SELECT 1 FROM payment_transactions p WHERE p.payable_type = 'Booking' AND p.payable_id = bookings.id AND p.status = 'failed') AS failed
        FROM bookings WHERE status = 'completed' AND deleted_at IS NULL
      SQL
      # Lessons that v1 never finished, and requests that the coach never answered.
      STILL_OPEN = "SELECT id, round(coalesce(sub_total, 0) * 100)::bigint AS cents FROM bookings WHERE status IN ('waiting_for_confirmation', 'upcoming', 'cancellation_pending') ORDER BY start_at, id".freeze
      # Left out by the import for a person to settle (findings 9.19; plan, pieces 7 and 8).
      BY_HAND = %w[cancellation_pending_in_v1 hot_slot_open weather_request_open still_open_after_its_end credit_lesson_with_no_usable_wallet].freeze

      def self.call(now: Time.current)
        raise NothingImported, "v2 holds no import from v1, so there is nothing to check." unless V1Import.exists?

        Run.without_sql_log { new(now).call }
      end

      def initialize(now)
        @now = now
        @until = (now.in_time_zone.to_date + Series::Extend::AHEAD_DAYS).in_time_zone
        @lines = Noted.lines
        @failed = 0
      end

      def call
        everything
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

      def everything
        EVERYTHING.each do |table, sql|
          ids = Source.rows(sql).pluck("id").to_set
          left_out, moved = V1Import.where(v1_table: table).pluck(:v1_id, :v2_id).select { ids.include?(_1.first) }.uniq(&:first).partition { _1.last.nil? }
          missing = ids.size - moved.size - left_out.size
          line missing.zero?, "v1's #{table == 'users' ? 'people' : 'lessons, past ones too'}: #{ids.size} in v1, #{moved.size} in v2, " \
                              "#{left_out.size} left out with a reason, #{missing} not accounted for"
        end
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
        by_hand.sort.each do |reason, count|
          @lines << "note  left out for a person to settle, #{reason}: #{count}"
          still_open if reason == "still_open_after_its_end"
        end
        aside = V1Import.where(v1_table: "recurring_lessons", v2_table: nil).group(:skip_reason).count
        aside.sort.each { |reason, count| @lines << "note  weekly lessons not moved, #{reason}: #{count}" }
        changed_hours
        credit_left_behind
        no_name
        taken_for_lessons_left_behind
        credit_below_zero
        odd_numbers
        two_at_once
        no_price
        under_way
        cant_tell
        not_paid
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

      # Moved without a name (findings 9.14). A student reads "New student" until they give one. A coach's page and
      # its address are made from the start of their email, so each needs a name in v1 before the last import.
      def no_name
        logins = User.where(name_needed: true, id: V1Import.where(v1_table: "users").select(:v2_id))
        profiles = CoachProfile.where(user_id: logins.select(:id)).select(:id)
        coaches = V1Import.where(v1_table: "coaches", v2_table: "coach_profiles", v2_id: profiles).pluck(:v1_id).sort
        @lines << "note  people who aren't coaches moved without a name, who give one at their first sign-in: #{logins.count - coaches.size}"
        @lines << "note  coaches moved without a name, to be given one in v1 before the night: #{coaches.size}"
        @lines << "    v1 coach ids: #{coaches.join(', ')}" if coaches.any?
      end

      # What v1 had taken for lessons that aren't in v2: it is in no balance and in no note above.
      def taken_for_lessons_left_behind
        CreditLeft.taken.group_by { _1["reason"] }.sort.each do |reason, rows|
          credit, card = rows.partition { CreditLeft.by_credit?(_1) }
          what = []
          what << "#{credit.sum { _1['minutes'].to_i }} minutes of credit for #{credit.size}" if credit.any?
          what << "#{Copy.money(card.sum { _1['cents'].to_i })} by card for #{card.size}" if card.any?
          @lines << "note  taken in v1 for lessons that didn't move, #{reason}: #{what.join(', ')}"
        end
      end

      # A Singapore mobile's 8 digits behind the code of a country whose numbers are longer. Which code is right can't be told.
      def odd_numbers
        ids = User.where(id: V1Import.where(v1_table: "users", v2_table: "users").select(:v2_id))
                  .where("whatsapp_number ~ '^\\+(1|44|61|86|91)[89][0-9]{7}$'").order(:id).ids
        @lines << "note  WhatsApp numbers that look like a Singapore mobile behind another country's code: #{ids.size}"
        @lines << "    v2 login ids: #{ids.join(', ')}" if ids.any?
      end

      # v2 has no credit below zero, so whatever such a student owes in lessons isn't carried over.
      def credit_below_zero
        row = Source.rows(BELOW_ZERO).first
        @lines << "note  credit below zero in v1, which starts at nothing in v2: #{row['n']} #{'balance'.pluralize(row['n'].to_i)}, #{row['minutes']} minutes"
      end

      # v2 refuses to book a coach twice for one time, but moves what v1 had booked so.
      def two_at_once
        coaches = moved_to_come.joins("JOIN lessons other ON other.coach_profile_id = lessons.coach_profile_id AND other.id > lessons.id " \
                                      "AND other.starts_at < lessons.ends_at AND other.ends_at > lessons.starts_at")
                               .where(other: { status: Lesson::OPEN_STATUSES }).pluck(:coach_profile_id)
        @lines << "note  pairs of lessons to come at the same time with one coach: #{coaches.size}"
        @lines << "    v2 coach ids: #{coaches.uniq.sort.join(', ')}" if coaches.any?
      end

      # UpcomingLessons#rate moves these as free, but for a price below zero, which gets the coach's own rate.
      def no_price
        moved = V1Import.where(v1_table: "bookings", v2_table: "lessons", v1_id: Source.rows(NO_PRICE).pluck("id")).select(:v2_id)
        lessons = moved_to_come.where(id: moved, paid_in_old_app: nil).order(:id).to_a
        @lines << "note  card lessons to come with no price in v1, free in v2 unless a price is given: #{lessons.size}"
        @lines << "    v2 lesson ids: #{lessons.map { "#{_1.id} (#{Copy.money(_1.price_cents)})" }.join(', ')}" if lessons.any?
      end

      # Among them a lesson that ended between v1's last minute and the import, which v1 may not have charged for.
      def still_open
        left_out = V1Import.where(v1_table: "bookings", skip_reason: "still_open_after_its_end").pluck(:v1_id).to_set
        rows = Source.rows(STILL_OPEN).select { left_out.include?(_1["id"]) }
        @lines << "    v1 booking ids: #{rows.map { "#{_1['id']} (#{Copy.money(_1['cents'].to_i)})" }.join(', ')}" if rows.any?
      end

      # At the import, not now: the check can run after such a lesson is over.
      def under_way
        lessons = Lesson.joins("JOIN v1_imports ON v1_imports.v2_table = 'lessons' AND v1_imports.v2_id = lessons.id").where(status: "confirmed")
                        .where("lessons.starts_at <= v1_imports.created_at AND lessons.ends_at > v1_imports.created_at").includes(:payer).order(:id).uniq
        @lines << "note  lessons under way at the move: #{lessons.size}"
        @lines << "    v2 lesson ids: #{lessons.map { "#{_1.id} (#{Copy.money(_1.price_cents)}, #{who_pays(_1)})" }.join(', ')}" if lessons.any?
      end

      # What CardChargesJob will do once it is over. With no card it is recorded as owed (its missed_by_holds_check?).
      def who_pays(lesson)
        payment = Lessons::Payment.new(lesson, now: @now)
        if lesson.paid_in_old_app then "paid in the old app"
        elsif payment.nothing_to_pay? then "nothing to pay"
        elsif payment.card_cents.zero? then "credit pays"
        elsif Payments::PlaceHold.card_for(lesson.payer) then "the card that moved pays"
        else "no card: the student owes it after the lesson"
        end
      end

      # The ones a coach can still give credit back for. An older one stays as it is.
      def cant_tell
        all = Lesson.where(paid_in_old_app: nil, id: V1Import.where(v1_table: "bookings", v2_table: "lessons", v1_id: Source.rows(CANT_TELL).pluck("id")).select(:v2_id))
        lessons = all.where("lessons.ends_at >= ?", @now - Waivable::WAIVABLE_FOR).order(:id).to_a
        @lines << "note  moved lessons whose payment in v1 can't be told: #{all.count}, of them #{lessons.size} that ended in the last 2 weeks or are to come"
        @lines << "    v2 lesson ids: #{lessons.map { "#{_1.id} (#{Copy.money(_1.price_cents)})" }.join(', ')}" if lessons.any?
      end

      # The lessons that read "Not paid in the old app", with what v1 asked for them. Their names are in the admin panel, not
      # here: Google keeps what the check prints. A lesson v1 had no price for reads so too, though nobody owes for it.
      def not_paid
        moved = V1Import.where(v1_table: "bookings", v2_table: "lessons", v2_id: Lesson.not_paid_in_old_app.select(:id)).pluck(:v1_id, :v2_id).to_h
        free, owed = Source.rows(FINISHED).select { moved.key?(_1["id"]) }.partition { _1["cents"].to_i.zero? }
        failed = owed.count { [ true, "t" ].include?(_1["failed"]) }
        @lines << "note  finished lessons that weren't paid in v1: #{owed.size}, #{Copy.money(owed.sum { _1['cents'].to_i })} in all " \
                  "(a payment failed: #{failed}, no payment recorded: #{owed.size - failed}). HiCoach charges nothing for them"
        @lines << "    who, which coach, when and how much: /admin/lessons?view=not_paid_in_old_app in the admin panel" if owed.any?
        @lines << "    v2 lesson ids on that list with no price in v1, so nothing to settle: #{free.map { moved[_1['id']] }.sort.join(', ')}" if free.any?
      end

      def moved_to_come
        Lesson.where(id: V1Import.where(v1_table: "bookings", v2_table: "lessons").select(:v2_id), status: Lesson::OPEN_STATUSES).where("lessons.ends_at > ?", @now)
      end

      # The lessons, not safe as Payments::CardGrace.paid_at_once is, that must have their hold within a day of the
      # import, and whose payer has a card to add. The first run of the holds job cancels each whose time for it is
      # past by then, with nobody asked, so the jobs must run well before the first of them is.
      def start_jobs_by
        need_card = Payments::CardGrace.without_card(@now)
        at_once = Payments::CardGrace.paid_at_once.ids
        @lines << "note  people with a lesson to come that needs a card, and no card: #{need_card.map(&:payer_id).uniq.size}, with #{need_card.size} such #{'lesson'.pluralize(need_card.size)}. " \
                  "HiCoach asks each of them once their lesson is 6 days away"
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
