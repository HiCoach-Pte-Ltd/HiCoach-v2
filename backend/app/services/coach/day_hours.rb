module Coach
  # Every night (DayHoursJob): each coach's days that are over are saved as they were on the day
  # (CoachDayHours; Joshua, 17 Dec 2026), then the busy times that ended more than a day ago are
  # deleted, for coaches and students alike. Only the hourly totals stay, never the times themselves.
  #
  # A coach's saved days run from their first lesson to yesterday. Any day without a row is saved,
  # so the first run saves every past day at once, using the weekly hours as they are set then, and a
  # night that was missed is caught up the next. A coach who closed their account is left out, so the
  # totals deleted at closing (Q60) aren't saved back.
  module DayHours
    KEEP_BUSY = 1.day

    def self.sweep(now: Time.current)
      # A coach who closed their account has their totals deleted at closing (Q60, waits for Joshua);
      # the calendar is gone, so there is nothing to read them back from, and no screen shows them.
      # Leaving them out of the save keeps them deleted instead of rebuilt the next night. They are
      # not treated as "unsaved", so their old busy times are still cleared below.
      unsaved_users = CoachProfile.where.not(user_id: Identity::Access.closed.select(:id))
                                  .find_each.reject { |coach| save(coach, now: now) }.map(&:user_id)
      # A coach whose days could not be saved keeps their busy times until a night they are.
      CalendarBusyBlock.where(ends_at: ...now - KEEP_BUSY).where.not(user_id: unsaved_users).delete_all
    end

    # Saves the coach's days that are over and have no row yet. true, or false when it failed (reported).
    def self.save(coach, now:)
      now = now.in_time_zone
      taught = TaughtTime.new(coach, now: now)
      first = taught.first_on
      yesterday = now.to_date - 1
      return true if first.nil? || first > yesterday

      dates = (first..yesterday).to_a - coach.day_hours.pluck(:on)
      return true if dates.empty?

      hours = OpenHours.new(coach, taught: taught, now: now)
      rows = dates.map { |date| { coach_profile_id: coach.id, on: date, created_at: now, updated_at: now, **hours.day_columns(date) } }
      rows.each_slice(500) { CoachDayHours.insert_all(_1, unique_by: %i[coach_profile_id on]) }
      true
    rescue StandardError => e
      Rails.error.report(e, context: { coach_profile_id: coach.id })
      false
    end
  end
end
