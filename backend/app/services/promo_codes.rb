# Promo codes (spec, "Promo codes", the rules of 21 Dec 2026). HiCoach's own codes are made and stopped here,
# from the admin panel; a coach's own come with slice 11's piece 12. Nothing here changes a price: what a code
# takes off is PromoCodes::Price's (piece 13).
module PromoCodes
  # A code that can't be used; the message is what the person who typed it reads.
  class Refused < StandardError; end

  # A code is 4 to 20 capital letters and digits. It is kept that way, so "summer 10" is SUMMER10.
  WORD = /\A[A-Z0-9]{4,20}\z/
  # The most characters a code's box takes, and that a page keeps of what was typed: room for spaces and a slip.
  MAX_TYPED = 40
  MOST_WEEKS = 52
  # The most one of HiCoach's own codes takes off a lesson, so HiCoach never pays more for one use (Joshua, 23 Dec
  # 2026). Each lesson of a weekly one is a use. Kept on what is booked (promo_most_cents), so changing it here
  # changes nothing that was agreed.
  HICOACH_MOST_CENTS = 80_00

  # Every kind of space goes, the ones a paste brings too (no-break and zero-width).
  def self.word(typed) = typed.to_s.gsub(/[[:space:]\u200B-\u200D\uFEFF]+/, "").upcase

  # Minutes into the Singapore day, as a limit keeps a start time: 1050 -> "5:30 pm".
  def self.clock(minute) = format("%d:%02d %s", (minute / 60 - 1) % 12 + 1, minute % 60, minute < 720 ? "am" : "pm")

  APPROVERS_ONLY = "Only staff named to approve payouts can make or stop a HiCoach code.".freeze

  # A HiCoach code, from what staff typed on the admin page (every value a string or nil). HiCoach pays for
  # it, so only the staff who approve payouts make one. Raises Admin::Refused with what to change.
  def self.create_hicoach!(staff:, code:, kind:, value:, weekly:, weeks: nil, coaches: nil, sport_ids: nil,
                           lessons_from: nil, lessons_to: nil, from_time: nil, to_time: nil, max_uses: nil, ends_on: nil,
                           now: Time.current)
    raise Admin::Refused, APPROVERS_ONLY unless StaffMember.approves_payouts?(staff)

    code = word(code)
    raise Admin::Refused.new("A code is 4 to 20 letters and digits.", field: :code) unless WORD.match?(code)
    # A coach's own code can have the same word: on that coach's page theirs is found first (Find).
    raise Admin::Refused.new("#{code} is already a code.", field: :code) if PromoCode.hicoach.exists?(code: code)

    today = now.in_time_zone("Asia/Singapore").to_date
    first = day(lessons_from, "first lesson day", :lessons_from)
    last = day(lessons_to, "last lesson day", :lessons_to)
    raise Admin::Refused.new("The last lesson day can't be before the first.", field: :lessons_to) if first && last && last < first
    raise Admin::Refused.new("The last lesson day has passed. Pick today or later.", field: :lessons_to) if last && last < today

    last_day = day(ends_on, "last day", :ends_on)
    raise Admin::Refused.new("The last day has passed. Pick today or later.", field: :ends_on) if last_day && last_day < today

    sports = Array(sport_ids).uniq
    raise Admin::Refused.new("Pick the sports again.", field: "sport_ids[]") unless Sport.where(id: sports).count == sports.size

    from = minute(from_time, "earliest start", :from_time)
    to = minute(to_time, "latest start", :to_time)
    raise Admin::Refused.new("The latest start can't be before the earliest.", field: :to_time) if from && to && to < from

    PromoCode.create!(code: code, created_by: staff, **discount(kind, value), weekly_weeks: weekly_weeks(weekly, weeks),
                      only_coach_ids: coach_ids(coaches), only_sport_ids: sports,
                      lessons_from: first, lessons_to: last, from_minute: from, to_minute: to,
                      max_uses: whole(max_uses, "total limit", :max_uses), ends_on: last_day)
  rescue ActiveRecord::RecordNotUnique
    raise Admin::Refused.new("#{code} is already a code.", field: :code)
  end

  # Staff stop a HiCoach code: the same staff who make one.
  def self.stop_hicoach!(promo_code, staff:, now: Time.current)
    raise Admin::Refused, APPROVERS_ONLY unless StaffMember.approves_payouts?(staff)

    stop!(promo_code, now: now)
  end

  # Nobody can type the code from now on. It stays on what was booked with it (rule 15).
  def self.stop!(promo_code, now: Time.current)
    promo_code.update!(stopped_at: now) unless promo_code.stopped?
  end

  def self.discount(kind, value)
    case kind
    when "percent"
      percent = Integer(value.to_s, 10, exception: false)
      raise Admin::Refused.new("The percentage is a whole number from 1 to 100.", field: :value) unless percent&.between?(1, 100)

      { percent_off: percent }
    when "amount"
      match = /\A(\d{1,5})(?:\.(\d{2}))?\z/.match(value.to_s.strip)
      cents = match && match[1].to_i * 100 + match[2].to_i
      raise Admin::Refused.new("The amount is in dollars, like 10 or 10.50.", field: :value) unless cents&.positive?

      raise Admin::Refused.new("HiCoach pays at most #{Copy.money(HICOACH_MOST_CENTS)} for each lesson. Type #{HICOACH_MOST_CENTS / 100} or less.", field: :value) if cents > HICOACH_MOST_CENTS

      { amount_off_cents: cents }
    else raise Admin::Refused.new("Pick a percentage or an amount.", field: :kind)
    end
  end
  private_class_method :discount

  def self.weekly_weeks(weekly, weeks)
    case weekly
    when "first" then 1
    when "every" then nil
    when "weeks"
      count = Integer(weeks.to_s, 10, exception: false)
      raise Admin::Refused.new("The number of weeks is from 1 to #{MOST_WEEKS}.", field: :weeks) unless count&.between?(1, MOST_WEEKS)

      count
    else raise Admin::Refused.new("Pick which lessons of a weekly lesson get the discount.", field: :weekly)
    end
  end
  private_class_method :weekly_weeks

  # Booking page names, one on each line or separated by commas; none is every coach.
  def self.coach_ids(typed)
    slugs = typed.to_s.downcase.split(/[\s,]+/).reject(&:empty?).uniq
    found = CoachProfile.where(slug: slugs).pluck(:slug, :id).to_h
    missing = slugs - found.keys
    raise Admin::Refused.new("No coach has the booking page name #{missing.to_sentence}.", field: :coaches) if missing.any?

    found.values
  end
  private_class_method :coach_ids

  def self.day(value, name, field)
    return if value.blank?
    raise Date::Error unless value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    Date.iso8601(value.to_s)
  rescue Date::Error
    raise Admin::Refused.new("Pick the #{name} again.", field: field)
  end
  private_class_method :day

  # "17:30" -> 1050, minutes into the Singapore day.
  def self.minute(value, name, field)
    return if value.blank?

    match = /\A([01]\d|2[0-3]):([0-5]\d)\z/.match(value.to_s)
    raise Admin::Refused.new("Pick the #{name} again.", field: field) unless match

    match[1].to_i * 60 + match[2].to_i
  end
  private_class_method :minute

  def self.whole(value, name, field)
    return if value.blank?

    number = Integer(value.to_s, 10, exception: false)
    raise Admin::Refused.new("The #{name} is a whole number, 1 or more.", field: field) unless number&.between?(1, 1_000_000)

    number
  end
  private_class_method :whole
end
