module PromoCodes
  # The code a person typed, if they can use it here (spec, "Promo codes"): with this coach, for this sport,
  # for a lesson starting at starts_at (Singapore days and times), paid by this login. A coach's own code is
  # looked for before HiCoach's. Raises PromoCodes::Refused with what the person reads. It only reads: the
  # use is counted by whoever books with the code, inside its own transaction.
  module Find
    ZONE = "Asia/Singapore".freeze

    def self.call(typed:, coach:, sport:, payer:, starts_at: nil, package: false, now: Time.current)
      code = PromoCodes.word(typed)
      found = PromoCode.where(code: code, coach_profile_id: [ coach.id, nil ]).order(:coach_profile_id).first
      refuse "#{code.presence || 'That'} isn't a code we know. Check the spelling." unless found

      today = now.in_time_zone(ZONE).to_date
      refuse "#{code} has ended." if found.stopped? || (found.ends_on && today > found.ends_on)
      refuse "#{code} is for lessons, not packages." if package && !found.packages
      refuse "#{code} can't be used with this coach." if found.only_coach_ids.any? && found.only_coach_ids.exclude?(coach.id)
      refuse "#{code} can't be used for #{sport.name.downcase}." if found.only_sport_ids.any? && found.only_sport_ids.exclude?(sport.id)
      check_lesson_time(found, starts_at.in_time_zone(ZONE)) if starts_at
      refuse "You've already used #{code}." if found.uses.counted.exists?(user_id: payer.id)
      refuse "#{code} has been used as many times as it allows." if found.max_uses && found.uses.counted.count >= found.max_uses

      found
    end

    def self.check_lesson_time(found, start)
      first, last = found.lessons_from, found.lessons_to
      unless (first.nil? || start.to_date >= first) && (last.nil? || start.to_date <= last)
        days = [ ("from #{Copy.day(first)}" if first), ("until #{Copy.day(last)}" if last) ].compact.join(" ")
        refuse "#{found.code} is for lessons #{days}."
      end

      from, to = found.from_minute, found.to_minute
      minute = start.hour * 60 + start.min
      return if (from.nil? || minute >= from) && (to.nil? || minute <= to)

      times = [ ("from #{PromoCodes.clock(from)}" if from), ("until #{PromoCodes.clock(to)}" if to) ].compact.join(" ")
      refuse "#{found.code} is for lessons that start #{times}."
    end
    private_class_method :check_lesson_time

    def self.refuse(words) = raise(Refused, words)
    private_class_method :refuse
  end
end
