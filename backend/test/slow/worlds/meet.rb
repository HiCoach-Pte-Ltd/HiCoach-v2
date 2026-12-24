# MEET=1: the jobs that hold and take money run at the same moment as what the same people do about the same lesson: a
# package bought, rain, a cancellation, a debt paid, a payout asked for, the coach removed. Airwallex is a little way off and
# the database takes its time, so the two sides meet at many places. A seed doesn't tell the same story twice.
module Meet
  def self.pause(longest) = (sleep(rand * longest) if Thread.current[:meeting])

  # In front of SimBank's own lock, so the other side can go on while this one waits for its answer.
  module FarAway
    %i[customer create_customer card_setup intent consent create_payment confirm_hold capture release create_refund].each do |name|
      define_method(name) do |*a, **o|
        Meet.pause(0.04)
        super(*a, **o).tap { Meet.pause(0.04) }
      end
    end
  end

  # Most lessons are taught, soon after they are booked, and it rains a lot. (In a storm nearly every lesson is cancelled first.)
  DAY = Acts::DAY.merge(book: 90, book_weekly: 1, book_confirmed: 8, cancel: 2, cancel_late: 3, coach_cancel: 1, move: 2, propose: 1, coach_holiday: 0.05, change_holiday: 0, student_holiday: 0.1,
                        coach_weather: 10, student_weather: 10, buy_package: 1, package_with_code: 0.5, card_trouble: 3, pay_owed: 3, hold_lapses: 3, staff_length: 0.5, staff_move: 0.3, switch_off: 0.1, switch_on: 0.3).freeze

  def acts_this_tick(share)
    DAY.each { |name, n| (n * share * @scale).then { |x| (x.floor + (chance(x % 1) ? 1 : 0)).times { try(name) } } }
    answer_what_waits(share)
  end

  def free_time(coach, minutes, from: 2.hours, days: 20) = super(coach, minutes, from: from, days: [ days, 4 ].min)

  JOBS = %w[CardChargesJob CardHoldsJob PackageCreditsJob WeatherCreditJob PayoutsJob].freeze

  def run_job(name)
    return super if @meeting || @closing || !JOBS.include?(name) || !(l = meets(name)) || chance(0.1)

    acts = Array.new(chance(0.3) ? 2 : 1) { meeting_act(l, name) }.compact
    return super if acts.empty?

    note("MEET #{name} with #{acts.map(&:first).join(' and ')}, lesson #{l.id}")
    acts.each { |what, _| @counts[[ "meet #{name}", what ]] += 1 }
    @meeting = true
    job = -> { super(name) }
    begin at_once(*[ job, *acts.map(&:last) ].map { |act| -> { Thread.current[:meeting] = true; act.call } }) ensure @meeting = false end
  end

  # The jobs run up to a minute before a lesson ends, then in the minutes after it, and its people do something in each gap.
  # Now and then Airwallex's answers get lost just then.
  def run_jobs(from, to)
    return super if @closing

    ending = lessons.where(status: "confirmed", ends_at: (from + 3.minutes)..(to - 8.minutes)).to_a.uniq(&:ends_at)
    ending.sample(3, random: @r).sort_by(&:ends_at).each do |l|
      next if l.ends_at - 1.minute <= from

      super(from, l.ends_at - 1.minute)
      around(l, rain: chance(0.4)) if chance(0.7)
      usual, @bank.fault_rate = @bank.fault_rate, (chance(0.3) ? 0.3 : @bank.fault_rate)
      super(l.ends_at - 1.minute, l.ends_at + 1.minute + 30.seconds)
      3.times { super(now, now + 2.minutes); around(l) if chance(0.4) }
      @bank.fault_rate = usual
      from = now
    end
    super(from, to)
  end

  # Nobody acts while the books are closed.
  def close_books = (@closing = true) && super

  def around(l, rain: false)
    return unless (l = Lesson.find_by(id: l.id))
    act = (rain ? rain_on(l) : meeting_act(l, "around")) or return
    @counts[[ "around the end", act.first ]] += 1
    note("AROUND #{act.first}, lesson #{l.id} #{l.status}")
    act.last.call
    drain
  end

  # The coach says it, or the student, whom the coach answers when the two sides meet.
  def rain_on(l)
    c = coach_user(coach_of(l))
    return if @gone[c.id]
    if StudentWeatherReport.exists?(lesson_id: l.id, status: "waiting")
      return [ "agrees to rain", -> { call(:post, c, "coach/lessons/#{l.id}/weather_report/agree", {}, note: "MEET") } ]
    end
    at = iso(l.starts_at + (5 * @r.rand((([ now, l.ends_at ].min - l.starts_at) / 300).floor.clamp(1, 99))).minutes)
    if l.ends_at > now && chance(0.4) && (s = payer_of(l)) && !@gone[s.id] then [ "student's rain", -> { call(:post, s, "student/lessons/#{l.id}/weather", { stopped_at: at }, note: "MEET") } ]
    else [ "rain", -> { call(:post, c, "coach/lessons/#{l.id}/weather_report", { stopped_at: at }, note: "MEET") } ]
    end
  end

  # Some of what is picked can't be done to the lesson as it is: then something else.
  def meeting_act(l, name) = 8.times.lazy.filter_map { one_act(l, name) }.first

  # The lesson the job is about to take up.
  def meets(name)
    case name
    when "CardHoldsJob" then chance(0.25) && someone(lessons.where(status: "confirmed", starts_at: now..(now + 6.days + 5.minutes)).where.not(id: CardPayment.where(status: "held").select(:lesson_id)))
    when "PackageCreditsJob" then chance(0.08) ? someone(booked) : nil
    when "PayoutsJob" then chance(0.1) ? someone(recent(24)) : nil
    else someone(lessons.where(status: "confirmed", ends_at: ..now)) || someone(Payments::Charge.cancellations_owed.order(:created_at, :id)) || someone(lessons.where(id: UnpaidCharge.owing.select(:lesson_id)))
    end
  end

  def one_act(l, name)
    s, c = payer_of(l), coach_of(l)
    return if s.nil? || @gone[s.id] || @gone[c.user_id]

    case @r.rand(20)
    when 0..8
      add_card(s) unless card?(s)
      fine(s) if chance(0.7)
      pack = pick(Package.where(coach_profile: c).order(:created_at, :id).to_a) or return
      code = call(:post, s, "student/coaches/#{c.slug}/packages/#{pack.id}/pick")["code"] or return
      [ "package", -> { call(:post, s, "student/package_links/#{code}/buy", { auto_renew: chance(0.5) }, note: "MEET") } ]
    when 9..12
      if l.status == "confirmed" && l.starts_at <= now && l.ends_at > now - 1.hour then rain_on(l)
      elsif l.status == "confirmed" && l.starts_at.between?(now, now + 80.minutes)
        [ "rain before", -> { coach_cancels(l, "weather") } ]
      end
    when 13, 14 then l.status == "confirmed" && l.starts_at > now ? [ "cancel", -> { student_cancels(l) } ] : nil
    when 15, 16 then [ "pay owed", -> { call(:post, s, "student/card/pay", { shown_cents: owed_shown(s) }.compact, note: "MEET") } ]
    when 17 then [ "waiver", -> { call(:post, coach_user(c), "coach/lessons/#{l.id}/waiver", { minutes: 30 }, note: "MEET") } ]
    when 18 then [ "withdraw", -> { call(:post, coach_user(c), "coach/withdrawals", {}, note: "MEET") } ]
    when 19
      return if live_coaches.size < 4 || !chance(0.35)
      [ "coach removed", -> { staff("remove a coach") { Admin::CoachRemovals.remove(CoachProfile.find(c.id), reason: "Asked", by: User.find(@staff.id), now: now); @gone[c.user_id] = :removed } } ]
    end
  end
end
Sim.prepend(Meet)
SimBank.prepend(Meet::FarAway)
ActiveSupport::Notifications.subscribe("sql.active_record") { Meet.pause(0.006) if Thread.current[:meeting] && Kernel.rand < 0.3 }
