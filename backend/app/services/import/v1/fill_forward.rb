module Import
  module V1
    # After the import: v2's own code books each moved weekly lesson 4 weeks ahead, as its daily job
    # does for every weekly lesson (Series::Extend; docs/superpowers/plans/2026-12-12-v1-import.md,
    # piece 12; docs/migration/v1-findings.md, section 4, steps 9 and 10). This is the first time
    # v2's rules run on the moved data: each lesson made reserves credit where its payer has some with
    # that coach (Joshua, 12 Dec 2026, question 9.2), and a week that meets a coach's blocked date or
    # another lesson is skipped.
    #
    # Before that, moved credit pays for the moved lessons that were booked on a card (Joshua's rule of 12 Dec 2026 for
    # credit bought after booking; docs/decisions-to-check.md, M119): Credits::TopUp, as for any credit that arrives, so
    # the soonest lesson first, and the card pays what credit doesn't cover. Before, because those lessons are booked
    # already and the weeks made here come after them.
    #
    # It runs muted (Quiet.muted): nothing is queued, emailed or sent to an open app. The notices v2
    # records on the way (a skipped week) are removed, so nobody opens v2 to a list of them. It places
    # no hold and takes no charge: v2's timed jobs do that once they run.
    #
    # Everything happens in one transaction, and a dry run undoes it, so its counts are what a real run
    # would write. Running it again books nothing twice.
    module FillForward
      class NothingImported < StandardError; end

      Result = Data.define(:wrote, :paid_by_credit, :partly_by_credit, :moved_credit_minutes, :series, :lessons, :credit_minutes, :weeks_skipped, :notices_removed) do
        def to_s
          [ wrote ? "v1 fill forward: written to v2." : "v1 fill forward: dry run. Nothing was written to v2.",
            "moved lessons booked on a card that moved credit now pays for: #{paid_by_credit}, and part of #{partly_by_credit} more",
            "credit reserved for those: #{moved_credit_minutes} minutes",
            "weekly lessons filled: #{series}",
            "lessons made: #{lessons}",
            "credit reserved for them: #{credit_minutes} minutes",
            *weeks_skipped.sort.map { |reason, count| "weeks skipped, #{reason}: #{count}" },
            "notices removed: #{notices_removed}" ].join("\n")
        end
      end

      def self.call(write: false, now: Time.current)
        raise NothingImported, "v2 holds no import from v1, so there is nothing to fill forward." unless V1Import.exists?

        result = nil
        Quiet.muted do
          Run.without_sql_log do
            ApplicationRecord.transaction(requires_new: true) do
              result = fill(write, now)
              raise ActiveRecord::Rollback unless write
            end
          end
        end
        result
      rescue NothingImported
        raise
      rescue StandardError => error
        raise Run::Stopped.new(error), cause: nil
      end

      def self.fill(write, now)
        moved = RecurringSeries.where(status: "active", id: V1Import.where(v1_table: "recurring_lessons", v2_table: "recurring_series").select(:v2_id))
        skipped = SeriesWeek.where(recurring_series_id: moved.select(:id), status: "skipped")
        # shortcut: every notice's id is held in memory, fine on the cutover night when v2 has few;
        # mark the run's own notices another way if this ever runs on a busy v2.
        notices_before = Notification.pluck(:id)
        weeks_before = skipped.pluck(:id)

        topped_up = top_up
        made = moved.order(:created_at, :id).flat_map { Series::Extend.new(_1, now: now).call }
        Result.new(wrote: write, **topped_up, series: moved.count, lessons: made.size,
                   credit_minutes: Lesson.where(id: made.map(&:id)).sum(:reserved_credit_minutes),
                   weeks_skipped: skipped.where.not(id: weeks_before).group(:reason).count,
                   notices_removed: Notification.where.not(id: notices_before).delete_all)
      end
      private_class_method :fill

      # Gives moved credit to the lessons that are booked already. Run again it changes nothing: what they need is reserved.
      def self.top_up
        booked = Lesson.where(status: Credits::Settle::BOOKED)
        before = booked.pluck(:id, :reserved_credit_minutes).to_h
        CreditBatch.where(source: "moved").includes(:payer, coach_profile: :user).order(:id).each { Credits::TopUp.call(_1) }
        given = booked.where(id: before.keys).select { _1.reserved_credit_minutes > before[_1.id] }
        full, part = given.partition { _1.reserved_credit_minutes >= Credits::Settle.wanted_minutes(_1) }
        { paid_by_credit: full.size, partly_by_credit: part.size, moved_credit_minutes: given.sum { _1.reserved_credit_minutes - before[_1.id] } }
      end
      private_class_method :top_up
    end
  end
end
