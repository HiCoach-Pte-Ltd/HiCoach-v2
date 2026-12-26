module PromoCodes
  # The code a person typed, if they can use it here (spec, "Promo codes"): with this coach, for this sport,
  # for a lesson starting at starts_at (Singapore days and times) or for a package, paid by this login. A
  # coach's own code is looked for before HiCoach's; one of the coach's that has ended gives way to a HiCoach
  # code with the same word. Raises PromoCodes::Refused with what the person reads. It only reads: the use is
  # counted by whoever books with the code, inside its own transaction.
  module Find
    ZONE = "Asia/Singapore".freeze

    # time: false leaves the lesson's day and time to the caller, who asks check_time! once it knows which
    # lesson the code comes off.
    def self.call(typed:, coach:, sport:, payer:, starts_at: nil, package: false, time: true, now: Time.current)
      # Without the start, the day and time limits would pass unread.
      raise ArgumentError, "a lesson's code needs starts_at" unless starts_at || package

      code = PromoCodes.word(typed)
      refuse "That isn't a code we know. Check the spelling." unless WORD.match?(code)

      today = now.in_time_zone(ZONE).to_date
      # The coach's own sorts before HiCoach's (an empty coach sorts last).
      both = PromoCode.where(code: code, coach_profile_id: [ coach.id, nil ]).order(:coach_profile_id).to_a
      found = both.find { !ended?(_1, today) } || both.first
      refuse "#{code} isn't a code we know. Check the spelling." unless found
      refuse "#{code} has ended." if ended?(found, today)
      # HiCoach's own codes are for lessons only (rules 6 and 7), whatever their row says.
      refuse "#{code} is for lessons, not packages." if package && (found.hicoach? || !found.packages)
      refuse "#{code} can't be used with this coach." if found.only_coach_ids.any? && found.only_coach_ids.exclude?(coach.id)
      refuse "#{code} can't be used for #{sport.name.downcase}." if found.only_sport_ids.any? && found.only_sport_ids.exclude?(sport.id)
      check_time!(found, starts_at) if starts_at && time
      refuse "#{code} is for students new to this coach." if found.new_students_only && CoachStudent.booked.exists?(coach_profile: coach, payer: payer)
      Uses.refuse_if_spent!(found, payer, now: now)

      found
    end

    # Refused unless a lesson starting then is inside the code's lesson days and times (HiCoach's codes have them).
    def self.check_time!(code, starts_at) = check_lesson_time(code, starts_at.in_time_zone(ZONE))

    def self.lesson_time?(code, starts_at)
      check_time!(code, starts_at)
      true
    rescue Refused
      false
    end

    def self.ended?(code, today) = code.stopped? || (code.ends_on.present? && today > code.ends_on)
    private_class_method :ended?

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
