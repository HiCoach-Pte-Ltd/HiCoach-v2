# A job that goes on when one record fails has finished also when all of them failed. This keeps what its last runs
# couldn't do, for the panel's "Timed work" page (Admin::TimedWork). It changes nothing about what is tried, or when again.
#
# Kept as rows of JobRun once a run is over:
# - "run CardHoldsJob": when it last ran, and in details how the last run in which something failed went.
# - "failing CardHoldsJob Lesson <id>": a record that failed in every run since the row was made. It goes with the first
#   run that did it, or had nothing to do for it any more.
#
# A failure that is reported while the job runs counts by itself, when the report names its record: "Lesson <id>"
# (config/initializers/failures_of_jobs.rb). One that Airwallex didn't answer for, or refused, is only logged, so the
# code that logs it says so here as well: KeepsFailures.not_done.
module KeepsFailures
  extend ActiveSupport::Concern

  # A record as the reports and the log name it, with the word before its id.
  NAMED = /(\w+) (\h{8}-\h{4}-\h{4}-\h{4}-\h{12})/
  RECORDS = {
    "Lesson" => "Lesson", "Payment" => "CardPayment", "hold" => "CardPayment", "CardRefund" => "CardRefund", "Payout" => "Payout",
    "GroupClass" => "GroupClass", "class" => "GroupClass", "GroupClassPlace" => "GroupClassPlace", "place" => "GroupClassPlace",
    "month" => "ClassMonth", "PackagePurchase" => "PackagePurchase", "package_purchase" => "PackagePurchase",
    "package_not_renewed" => "PackagePurchase", "CoachProfile" => "CoachProfile", "User" => "User", "CardDispute" => "CardDispute"
  }.freeze

  # For code that runs in such a job, and elsewhere too: there it does nothing. words: "Lesson <id>".
  def self.not_done(words, error)
    job = ActiveSupport::ExecutionContext.to_h[:job]
    job.not_done(words, error) if job.is_a?(KeepsFailures)
  end

  included { around_perform { |job, run| job.keeping_failures(&run) } }

  # One of the records this run has something to do for.
  def take_up(words) = KeepsFailures.record(words)&.then { taken_up << _1 }

  # A payer's account that is switched off isn't a failure: it waits for a person.
  def not_done(words, error)
    record = KeepsFailures.record(words) or return
    failures[record] ||= error.is_a?(Payments::Unavailable) ? "airwallex" : "error" unless error.is_a?(Payments::AccountOff)
  end

  # What was reported while it ran. A step names no record: everything it was still to do is left.
  def reported(error, context)
    context.each { |key, value| not_done("#{key} #{value}", error) }
    stop_early if context.key?(:package_credits_step)
  end

  # The rest is left for the next run, so nothing is known about the records this one didn't come to.
  def stop_early = @stopped = true

  def keeping_failures
    result = yield
    finished = true
    result
  ensure
    stop_early unless finished
    # Asked for one record only (GiveClassPlacesJob), it says nothing about the others.
    keep_failures if arguments.empty?
  end

  # [ "Lesson", "<id>" ], or nil when the words name none that the panel can show.
  def self.record(words)
    word, id = words[NAMED] && [ $1, $2 ]
    [ RECORDS[word], id ] if RECORDS.key?(word)
  end

  private

  def taken_up = @taken_up ||= Set.new
  def failures = @failures ||= {}

  # The job's own work is done and saved by now: something wrong here is reported, and doesn't make the run fail.
  def keep_failures
    now = Time.current
    name = self.class.name
    failures.each { |(type, id), why| JobRun.keep!(JobRun.failing_name(name, type, id), at: now, details: { type: type, id: id, why: why }) }
    done = JobRun.failing(name).where.not(name: rows_of(failures.keys))
    done = done.where(name: rows_of(taken_up)) if @stopped
    done.delete_all

    failed = { failed_at: now.iso8601, counts: counts, stopped: @stopped.present? } if failures.any? || @stopped
    JobRun.keep!(JobRun.run_name(name), at: now, details: failed || JobRun.run_of(name)&.details || {})
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { failures_not_kept: self.class.name })
  end

  def rows_of(records) = records.map { |type, id| JobRun.failing_name(self.class.name, type, id) }

  # { "Lesson" => [ 12, 14 ] }: 12 of 14 lessons. [ 12 ] for a kind of record this job doesn't count (take_up).
  def counts
    failures.keys.group_by(&:first).to_h do |type, failed|
      taken = taken_up.select { _1.first == type }
      [ type, [ failed.size, (taken | failed).size ].first(taken.any? ? 2 : 1) ]
    end
  end
end
