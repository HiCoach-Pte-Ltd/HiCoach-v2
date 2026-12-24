module Admin
  # What the last runs of the jobs that hold, charge, pay out, pay back and ask about disputes couldn't do, for the
  # panel's Timed work page. The jobs keep it themselves (KeepsFailures).
  class TimedWork
    JOBS = {
      "CardHoldsJob" => "Card holds", "CardChargesJob" => "Lesson charges", "ClassPaymentsJob" => "Class payments",
      "GiveClassPlacesJob" => "Class waiting lists", "PackageCreditsJob" => "Packages", "CardRefundsJob" => "Refunds",
      "PayoutsJob" => "Payouts", "DisputesJob" => "Bank disputes"
    }.freeze
    RECORDS = {
      "Lesson" => "lesson", "CardPayment" => "hold", "GroupClass" => "class", "GroupClassPlace" => "class place",
      "ClassMonth" => "class month", "PackagePurchase" => "package", "CardRefund" => "refund", "Payout" => "payout",
      "CoachProfile" => "coach", "User" => "account", "CardDispute" => "dispute"
    }.freeze
    WHY = { "airwallex" => "Airwallex didn't answer, or refused", "error" => "An error in HiCoach" }.freeze
    # A record is named once it has failed for this long: a short outage mends itself, and every job here has run at least
    # three times by then.
    LISTED_AFTER = 3.hours
    ROWS = 100

    Failing = Data.define(:record, :work, :since, :last_at, :why)
    # failed: "12 of 14 lessons failed", in the last run in which something did, at failed_at.
    Run = Data.define(:work, :last_at, :failed, :failed_at) do
      def failed_last? = failed_at && failed_at.to_i == last_at.to_i
    end

    # The rows of the records named on the page. The number on its link counts them.
    def self.failing(now:) = JobRun.failing.where(created_at: ..(now - LISTED_AFTER))

    def initialize(now:) = @now = now

    # Those failing longest first.
    def rows = @rows ||= self.class.failing(now: @now).order(:created_at, :id).limit(ROWS)

    # shortcut: what each record is of (its lesson, coach, payer) is read one by one, of at most ROWS. Read them at once if this page gets slow.
    def failing
      found = rows.group_by { _1.details["type"] }.to_h { |type, of| [ type, type.constantize.where(id: of.map { |row| row.details["id"] }).index_by(&:id) ] }
      rows.filter_map do |row|
        record = found.dig(row.details["type"], row.details["id"]) or next
        Failing.new(record: record, work: JOBS[row.name.split.second], since: row.created_at, last_at: row.finished_at, why: WHY[row.details["why"]])
      end
    end

    def runs
      kept = JobRun.where(name: JOBS.keys.map { JobRun.run_name(_1) }).index_by(&:name)
      JOBS.map do |job, work|
        run = kept[JobRun.run_name(job)]
        failed_at = run&.details&.dig("failed_at")
        Run.new(work: work, last_at: run&.finished_at, failed: (words(run.details) if failed_at), failed_at: failed_at&.to_time)
      end
    end

    private

    # "12 of 14 lessons and 1 hold failed", and that it stopped early.
    def words(details)
      counted = details["counts"].map do |type, (failed, of)|
        [ failed, ("of #{of}" if of), RECORDS[type].pluralize(of || failed) ].compact.join(" ")
      end
      [ ("#{counted.to_sentence} failed" if counted.any?), ("part of the work stopped before it was done" if details["stopped"]) ].compact.join(", and ")
    end
  end
end
