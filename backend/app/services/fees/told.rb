module Fees
  # Every coach is told of a change to the fee on the day staff enter it, and of one that is called off:
  # a notice in the app and on the phone, and an email (spec, "Changing the fee").
  #
  # Claude's choices, 22 Dec 2026, until Joshua says otherwise: every login with a coach profile is told,
  # listed or not. The email is not a reminder: it also goes to a coach who stopped reminder emails,
  # because it changes what they are paid, and it has no stop link. A switched-off account gets neither.
  module Told
    KINDS = %w[fee_change fee_change_cancelled].freeze

    # After the change is saved for good: the telling is another process's work (FeeNoticeJob).
    def self.queue(fee, kind) = ActiveRecord.after_all_transactions_commit { FeeNoticeJob.perform_later(fee.id, kind) }

    def self.coaches = User.where(id: CoachProfile.select(:user_id)).where.not(id: Identity::Access.shut.select(:id))

    # How many coaches have this notice, for the admin page.
    def self.told(fee, kind) = Notification.where(kind: kind).where("data->>'fee_id' = ?", fee.id)

    # Tells each coach once. Run again after a fault, it passes over the coaches already told, and emails
    # the ones whose email was never queued. One coach's fault doesn't keep the rest waiting: it is raised
    # at the end, so the job runs again.
    #
    # A change called off before its telling ran is told to nobody, one called off part of the way through
    # is told to nobody more, and a change that is off is told only to the coaches who heard of it.
    def self.send_for(fee, kind)
      off = kind == "fee_change_cancelled"
      return if fee.cancelled? && !off

      data = data_for(fee)
      fault = nil
      # A coach an earlier run told, whose email it couldn't queue, gets the email now.
      told(fee, kind).where(emailed_at: nil, user_id: coaches.select(:id)).includes(:user).find_each do |notice|
        email(notice)
      rescue StandardError => e
        fault = e
      end
      heard = off ? coaches.where(id: told(fee, "fee_change").select(:user_id)) : coaches
      heard.where.not(id: told(fee, kind).select(:user_id)).find_each do |user|
        notice = record(user, fee, kind, data) or break
        email(notice)
      rescue StandardError => e
        fault = e
      end
      raise fault if fault
    end

    # One coach's notice, or nil once the change is off. The fee is read again for each coach, under a
    # lock that a cancel waits for (Change.cancel! locks the same row). So a cancel lands between two
    # coaches, never in the middle of one, and its own telling, queued once it is saved, finds every
    # coach who was told.
    def self.record(user, fee, kind, data)
      Fee.transaction do
        next if kind == "fee_change" && Fee.lock("FOR SHARE").where(id: fee.id).pick(:cancelled_at)

        Notify.record(user: user, kind: kind, data: data)
      end
    end

    # What the notice says, kept on it, so a later change to the fee doesn't reword an older notice:
    # the changed fee's rules, and the rules of the fee in force on the day of telling.
    def self.data_for(fee)
      now = Fees.now
      { fee_id: fee.id, starts_on: fee.starts_at.in_time_zone(Change::ZONE).to_date.iso8601,
        rule: fee.rule, package_rule: fee.package_rule, now_rule: now.rule, now_package_rule: now.package_rule }
    end

    def self.title(kind, data)
      kind == "fee_change" ? "HiCoach's fee changes on #{day(data)}" : "HiCoach's fee isn't changing on #{day(data)}"
    end

    # The sentences of the notice and of the email.
    def self.lines(kind, data)
      takes = "#{data.fetch('now_rule')} from each payment, and #{data.fetch('now_package_rule')} from a package"
      return [ "The change to HiCoach's fee from #{day(data)} is off.", "HiCoach still takes #{takes}." ] if kind == "fee_change_cancelled"

      [ "From #{day(data)}, HiCoach takes #{data.fetch('rule')} from each payment, and #{data.fetch('package_rule')} from a package.",
        "Until then it takes #{takes}.",
        "Lessons, classes and packages booked before that day keep the fee they were booked at.",
        "From that day, the new fee is on new bookings, on the weeks a weekly lesson or class adds, and on a package that renews." ]
    end

    def self.day(data) = Date.iso8601(data.fetch("starts_on")).strftime("%a %-d %b %Y")

    # The email is queued first and marked after: if queueing fails, the notice doesn't say an email went
    # that never did.
    def self.email(notice)
      user = notice.user
      return unless Emails.on? && user.email.present? && !Emails.sample?(user)

      FeeMailer.change(notice).deliver_later
      notice.update_columns(emailed_at: Time.current)
    end
    private_class_method :data_for, :day, :email, :record
  end
end
