module Import
  module V1
    # One run of the import from v1 (docs/superpowers/plans/2026-12-12-v1-import.md).
    #
    # - It loads into a v2 that holds no import yet, and refuses a second load (AlreadyImported): to
    #   import again, v2's database is emptied first. So a run never changes or deletes a row. v2 may
    #   hold logins of its own already (staff who signed in before the import): those are left as they are.
    # - Every step runs inside one transaction: a run that stops anywhere leaves v2 as it was.
    # - A dry run does the same work and then undoes it, so its counts are exactly what a real run
    #   would write, and it finds the rows v2's database would refuse.
    # - Quiet is on throughout: nothing reaches a person and no money or credit moves.
    # - Given a scrub (a rehearsal: ContactScrub), every contact is replaced as the last step, inside
    #   the same transaction, so what is written never holds a real address. Without one nothing is
    #   replaced, and a database named as a rehearsal is refused.
    module Run
      class AlreadyImported < StandardError; end
      # A v1 row was recorded both as written and as left out.
      class WrittenAndLeftOut < StandardError; end

      # A run that failed. A database error's own message can quote a person's row, so only the kind of
      # error, the step it was in, the database rule that was broken and the place in the code are kept.
      class Stopped < StandardError
        def initialize(error, step = nil)
          rule = error.cause.try(:result)&.error_field(PG::PG_DIAG_CONSTRAINT_NAME)
          place = error.backtrace_locations&.find { _1.path.start_with?(Rails.root.to_s) }
          super([ "The v1 import stopped and nothing was written: #{[ error.class, error.cause&.class ].compact.join(' from ')}", ("in the step #{step.class.name.demodulize}" if step&.class&.name), rule, place ].compact.join(", "))
        end
      end

      # steps: what a test puts in place of the real ones.
      def self.call(write: false, test_accounts: People::TEST_ACCOUNTS, steps: [ People.new(test_accounts:), Coaches.new, Students.new, Credit.new, WeeklyLessons.new, UpcomingLessons.new, PastLessons.new, Chats.new, AboutCoaches.new ], scrub: nil)
        raise AlreadyImported, "v2 already holds an import from v1. Empty v2's database before importing again." if V1Import.exists?

        scrub ? scrub.check_site! : ContactScrub.check_plain_import!

        report = Report.new(wrote: write)
        step = nil
        Quiet.during do
          without_sql_log do
            ApplicationRecord.transaction(requires_new: true) do
              steps.each { |each| (step = each).call(report) }
              step = nil
              raise WrittenAndLeftOut if V1Import.group(:v1_table, :v1_id).having("count(*) > 1 AND bool_or(v2_table IS NULL)").exists?
              report.contacts = scrub.call if scrub
              raise ActiveRecord::Rollback unless write
            end
          end
        end
        report
      rescue AlreadyImported, ContactScrub::Refused, AboutCoaches::ColumnsNotAsExpected
        raise
      rescue StandardError => error
        raise Stopped.new(error, step), cause: nil
      end

      # The SQL log would hold every email and password hash the import reads and writes, and the
      # scrub's keep list.
      def self.without_sql_log
        logger, ActiveRecord::Base.logger = ActiveRecord::Base.logger, nil
        yield
      ensure
        ActiveRecord::Base.logger = logger
      end
    end
  end
end
