module Coach
  # Where New lesson's time starts (issue #261): the coach's next free hour inside their weekly hours,
  # from now, skipping holidays and whatever takes a slot in FreeSlots (lessons, classes, series holds,
  # Google Calendar busy time). nil when nothing is free in the next DAYS days, or the coach has no
  # weekly hours; the app then keeps its own default.
  module NextFreeTime
    DAYS = 28

    # The slot's start, or nil.
    def self.call(coach_profile, length_minutes:, now:)
      today = now.in_time_zone.to_date
      last = today + DAYS - 1
      diary = FreeSlots::Diary.new(coach_profile, from: today, to: last)
      (today..last).each do |date|
        slots = FreeSlots.new(coach_profile, date: date, length_minutes: length_minutes, now: now, diary: diary).call[:slots]
        free = slots.find { _1[:state] == "free" }
        return Time.zone.parse(free[:starts_at]) if free
      end
      nil
    end
  end
end
