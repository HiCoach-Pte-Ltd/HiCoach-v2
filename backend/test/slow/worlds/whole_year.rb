# WHOLE_YEAR=1: 60 weeks without a break, with few people and every rule that needs time. Runs with YEAR2, for its fee change,
# its removed coach, its second parents and the two yearly statements.
#
# - Four students buy a package that lasts 52 weeks and stop coming. Its end is told 14 days before. Two of them book one
#   lesson for after the last day. What nobody booked ends unused.
# - Three students come every week all year, on packages that renew by themselves. The price of one changes halfway.
# - Cards expire, 1 to 13 months after they were saved. The bank refuses most of them from then on, and still takes some.
#   Half of their owners need days to add another.
# - A coach is away for six weeks, and their weekly lessons go on after it.
# - The children turn 18 in the second year.
module WholeYear
  # An expired card, in front of the bank's own answer.
  module Expiring
    def complete_setup(intent, **o)
      month = Time.current.in_time_zone.to_date >> (1 + @random.rand(13))
      super(intent, **{ expiry_month: month.month, expiry_year: month.year }.merge(o))
    end

    def confirm_hold(intent_id, customer_id:, consent_id:)
      return super if @declines[customer_id] || !refuses?(@consents[consent_id])

      begin
        @declines[customer_id] = "card_expired"
        super
      ensure
        @declines.delete(customer_id)
      end
    end

    # Some banks go on with the new card's number.
    def refuses?(card) = card && Date.new(card.expiry_year, card.expiry_month, -1) < Time.current.in_time_zone.to_date && card.id[/\d+/].to_i % 4 != 0
  end
  SimBank.prepend(Expiring)

  AWAY = 42

  def build_world(**)
    super
    Package.where(hours: [ 10, 5 ]).update_all(expiry_weeks: 52)
    # Born 17 years ago when it starts: 18 in the year that comes.
    Learner.where.not(birth_year: nil).update_all(birth_year: @start.year - 17)
    @quiet, @regular = @students.first(4), @students[4, 3]
    @last_booked = {}
  end

  def live_students = super - @quiet

  def pair
    s, c = super
    [ s, c ] if s && !@quiet.include?(s)
  end

  def card?(s) = PaymentCard.active.where(user: s).any? { !_1.expired?(now.in_time_zone.to_date) }

  def acts_this_tick(share)
    super
    return if @bank.down || Paused.on?

    try(:quiet_buys) if now < @start + 20.days && chance(0.1)
    try(:book_after_the_last_day) if chance(0.05)
    try(:come_every_week) if chance(0.05)
  end

  def do_quiet_buys
    s = @quiet.find { !PackagePurchase.exists?(payer: _1, status: "paid") } or return
    i = @quiet.index(s)
    coach = @coaches[i % 2]
    return if @gone[coach.user_id]

    buy_hours(s, coach, i < 2 ? 10 : 5, false)
  end

  # hours: 10 are paid to the coach a lesson at a time, 5 at once.
  def buy_hours(s, coach, hours, renews)
    add_card(s) unless card?(s)
    pack = Package.find_by(coach_profile: coach, hours: hours) or return
    a = call(:post, s, "student/coaches/#{coach.slug}/packages/#{pack.id}/pick", note: "WHOLE YEAR")
    fine(s)
    buy(s, a["code"], auto_renew: renews) if a.ok?
  end

  # In its last days, for a day after them: the hour stays theirs.
  def do_book_after_the_last_day
    b = CreditBatch.where(payer_id: @quiet.values_at(0, 2).map(&:id), expires_on: now.to_date..now.to_date + 10).where.not(package_purchase_id: nil).order(:id)
                   .find { !@last_booked[_1.payer_id] && _1.left_minutes >= 60 } or return
    s, coach = @by_id[b.payer_id], @coach_by_id[b.coach_profile_id]
    at = free_time(coach, 60, from: (b.expires_on + 2).in_time_zone - now, days: 5) or return
    a = call(:post, s, "student/coaches/#{coach.slug}/booking", { times: [ iso(at) ], length: 60, repeat: false, sport_id: b.sport_id, learner_id: (learner(s).id if s.roles.include?("parent")), court_booker: "coach" }.compact, note: "AFTER THE LAST DAY")
    return unless a.ok?

    drain
    l = Lesson.where(payer: s, status: "waiting_for_coach").order(:created_at).last or return
    @last_booked[s.id] = l.id if call(:post, coach_user(coach), "coach/bookings/#{l.id}/accept").ok?
  end

  def do_come_every_week
    s = pick(@regular)
    coach = @coaches[@regular.index(s) % 2]
    return if @gone[s.id] || @gone[coach.user_id]

    unless CreditBatch.where(payer: s, coach_profile: coach).any? { _1.left_minutes >= 60 } || PackagePurchase.paid.exists?(payer: s, coach_profile: coach, auto_renew: true)
      return buy_hours(s, coach, 10, true)
    end
    return if RecurringSeries.exists?(payer: s, coach_profile: coach, status: "active") || Lesson.exists?(payer: s, coach_profile: coach, status: "waiting_for_coach")

    at = free_time(coach, 60, days: 7) or return
    a = call(:post, s, "student/coaches/#{coach.slug}/booking", { times: [ iso(at) ], length: 60, repeat: true, sport_id: @tennis.id, learner_id: (learner(s).id if s.roles.include?("parent")), court_booker: "coach" }.compact, note: "EVERY WEEK")
    @met["began to come every week: #{a.ok? ? 'yes' : a.code}"] += 1
  end

  def year2_day(d)
    super
    cards_expire
    away(d)
    turn_18(d)
    return unless d == 180

    pack = Package.find_by(coach_profile: @coaches[0], hours: 10)
    pack.update!(price_cents: pack.price_cents + 2000)
  end

  def cards_expire
    ended = PaymentCard.active.select { Date.new(_1.expiry_year, _1.expiry_month, -1) == now.to_date }
    @met["cards that expired"] += ended.size
    ended.each { |c| @without_card[c.user_id] = now + (2 + @r.rand(12)).days if chance(0.5) }
  end

  def away(d)
    coach = @coaches[1]
    if d >= 200 && @away.nil? && !@gone[coach.user_id]
      away = now.to_date + 10..now.to_date + 9 + AWAY
      a = call(:post, coach_user(coach), "coach/holidays", { starts_on: away.first.iso8601, ends_on: away.last.iso8601 }, note: "SIX WEEKS")
      return if a.code == "account_switched_off" # by staff, for a while: asked again tomorrow
      return wrong!("the coach can't be away for six weeks: #{a.status} #{a.code}") unless a.ok?

      @away = away
      @weekly_before = RecurringSeries.where(coach_profile: coach, status: "active").ids
    elsif @away && now.to_date == @away.last + 9
      still = Lesson.where(coach_profile: coach, status: %w[confirmed completed], starts_at: @away.first.in_time_zone...(@away.last + 1).in_time_zone, created_at: ...@away.first.in_time_zone)
      wrong!("#{still.count} lessons on days the coach was away: #{still.ids}") if still.exists?
      on = RecurringSeries.where(id: @weekly_before, status: "active").to_a
      none = on.reject { |s| Lesson.where(recurring_series_id: s.id).exists?(starts_at: (@away.last + 1).in_time_zone..) }
      wrong!("weekly lessons that didn't go on after the holiday: #{none.map(&:id)}") if none.any?
      @met["weekly lessons that went on after six weeks away"] += on.size - none.size
    end
  end

  # From the year they turn 18 the birth year isn't offered any more. The parent can still change the name.
  def turn_18(d)
    return unless now.year > @start.year && !@turned

    @turned = true
    @students.select { _1.roles.include?("parent") && !@gone[_1.id] }.each do |s|
      # Not learner(s): that is the parent, once they had a lesson of their own.
      kid = GuardianLink.where(parent_id: s.id).order(:created_at, :id).first.learner
      a = call(:patch, s, "student/children/#{kid.id}", { name: kid.name, birth_year: kid.birth_year, shown_name: kid.name, shown_birth_year: kid.birth_year.to_s })
      wrong!("#{kid.name} turns 18 and can't be saved: #{a.status} #{a.code}") unless a.ok?
      @met["children of 18"] += 1
    end
  end

  # Credit that ended unused was told before, once, and nobody can book with it any more.
  def check_credit_ends
    super
    CreditBatch.where(expires_on: now.to_date - 1).where.not(package_purchase_id: nil).includes(:credit_uses, package_purchase: :coach_earnings).each do |b|
      left = b.left_minutes
      next if left.zero? || @gone[b.payer_id] || @gone[@coach_by_id[b.coach_profile_id].user_id]

      weeks = ((b.expires_on - b.added_at.in_time_zone.to_date) / 7).to_i
      @met["credit of a package ended unused after #{weeks} weeks"] += 1
      next unless @quiet.any? { _1.id == b.payer_id }

      told = Notification.where(user_id: b.payer_id, kind: Credits::EndsSoon::KIND).select { _1.data["expires_on"] == b.expires_on.iso8601 }
      wrong!("#{@by_id[b.payer_id].name}: #{left} min ended on #{b.expires_on}, told #{told.map(&:created_at)}") if told.size != 1 || !(12..14).cover?((b.expires_on - told[0].created_at.in_time_zone.to_date).to_i)
      @met["quiet: ended after 52 weeks, with a lesson booked after it"] += 1 if b.credit_uses.any? { _1.status == "reserved" }
    end
  end

  def report
    super
    puts "WHOLE YEAR #{PackagePurchase.paid.where.not(renewed_from_id: nil).count} renewals, #{CreditExtension.count} extensions, lessons after the last day #{Lesson.where(id: @last_booked.values).pluck(:status)}, " \
         "expired unused #{CoachEarning.where(source: 'package_credit_expired').count} times, the bank said expired #{CardPayment.where(failure_code: 'card_expired').count} times"
  end
end
Sim.prepend(WholeYear)
