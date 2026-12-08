module Chat
  # The time between two moments that counts toward a coach's response time: the hours from 10 pm to
  # 10 am Singapore time are left out (spec, "Chat, 8 Dec 2026"). A message at 11 pm answered at
  # 10:30 am took 30 minutes; one at 9:30 pm answered at 10:15 am took 45 minutes.
  module AwakeTime
    FROM_HOUR = 10
    TO_HOUR = 22

    # Whole seconds counted from `from` to `to`.
    def self.seconds(from, to)
      from = from.in_time_zone
      to = to.in_time_zone
      return 0 if to <= from

      (from.to_date..to.to_date).sum do |day|
        opens = Time.zone.local(day.year, day.month, day.day, FROM_HOUR)
        closes = Time.zone.local(day.year, day.month, day.day, TO_HOUR)
        [ [ to, closes ].min - [ from, opens ].max, 0 ].max
      end.round
    end
  end
end
