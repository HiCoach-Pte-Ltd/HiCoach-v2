module Identity
  # Accounts nobody has signed in to for 3 years (docs/data-retention.md, "Inactive accounts", approved by
  # Joshua, 11 Dec 2026): the person is emailed, and 30 days later, if there is still no sign-in, the account
  # is closed as if they had closed it themselves (CloseAccount). Run every day by ClearOldRecordsJob.
  #
  # The policy leaves alone an account with money in its wallet or credit that can still be used. Here nothing
  # at all may be outstanding (CloseAccount#clear?), both on the day of the email and on the day of closing:
  # the same rule as for a person who closes their own account. Recommended: Claude's choice, 22 Dec 2026, as
  # is leaving alone an account on the staff list.
  #
  # An account staff switched off, a removed coach's too, is closed once it has been off for 3 years and nothing is
  # outstanding on it. Nobody is emailed first: the person can't sign in to keep it, and is told nothing while it is off.
  #
  # Any use of the app or the student pages while signed in counts (User#seen!), not only a new sign-in. For an
  # account moved from the old app, the 3 years start no earlier than the day it was moved.
  #
  # shortcut: everyone who is due is emailed in the same run. Spread them over days if a run comes to more than
  # Amazon SES sends in a day (the accounts moved from v1 on one night fall due on one day, 3 years later).
  class Inactive
    AFTER = 3.years
    NOTICE = 30.days

    # Returns { emailed, closed }: how many. One account that fails is reported, and the rest go on.
    def self.run(now: Time.current)
      off = count(switched_off(now)) { CloseAccount.new(_1, now: now).close_switched_off! }
      # With no way to send the email nobody is told, so nobody is closed either.
      return { emailed: 0, closed: off } unless Emails.on?

      told = quiet(now).where("inactive_told_at >= COALESCE(last_seen_at, users.created_at)")
      closed = count(told.where(inactive_told_at: ..now - NOTICE)) { CloseAccount.new(_1, now: now).close_inactive! }
      emailed = count(quiet(now).where.not(id: told.select(:id))) { tell(_1, now) }
      { emailed:, closed: closed + off }
    end

    # Whether the person was emailed and hasn't used HiCoach since.
    def self.told?(user)
      user.inactive_told_at.present? && user.inactive_told_at >= (user.last_seen_at || user.created_at)
    end

    # Closed because nobody signed in, not by the person themself.
    def self.closed?(user) = user.closed_at.present? && told?(user)

    # Accounts staff switched off 3 years ago and never switched on again.
    def self.switched_off(now)
      User.where(closed_at: nil, switched_off_at: ..now - AFTER).where.not(id: staff).where.not(id: moved_since(now - AFTER))
    end

    def self.moved_since(since) = V1Import.where(v2_table: "users", created_at: since..).where.not(v2_id: nil).select(:v2_id)

    def self.staff = StaffMember.active.where.not(user_id: nil).select(:user_id)

    # Accounts nobody has used for 3 years.
    def self.quiet(now)
      since = now - AFTER
      User.where(switched_off_at: nil, closed_at: nil).where.not(id: staff)
          .where("COALESCE(last_seen_at, users.created_at) < ?", since)
          .where.not(id: moved_since(since))
    end

    def self.tell(user, now)
      return false if user.email.blank? || Emails.sample?(user)
      return false unless CloseAccount.new(user, now: now).clear?

      # Sent here, not queued: the 30 days only start once the email has left. One that can't be sent is
      # reported and tried again the next day.
      InactiveMailer.closing(user, closes_at: now + NOTICE).deliver_now
      user.update_columns(inactive_told_at: now)
      true
    end

    def self.count(users)
      users.find_each.count do |user|
        yield user
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { inactive_account: "User #{user.id}" })
        false
      end
    end

    private_class_method :quiet, :switched_off, :staff, :moved_since, :tell, :count
  end
end
