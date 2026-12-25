# LATE_HOLIDAYS=1: credit runs out within weeks, and coaches take holidays off again after its last day. In between, the hour that
# came free goes to another lesson, whole or in part, the coach cancels that one after the last day, and the hour comes back for 4
# weeks (M158) and is booked again. No hour may be taught, booked or left more often than it was paid for (check_paid_minutes).
module LateHolidays
  # The app sells credit for 4 weeks or more. A week here, so that much of it runs out before the lessons it pays for.
  def build_world(...)
    super
    Package.where(expiry_weeks: 4).update_all(expiry_weeks: 1)
  end

  def acts_this_tick(share)
    super
    start_story if chance(0.25)
    missed_on_expired_credit
    remove_a_coach if now.to_date >= @start.to_date + 9 && live_coaches.any? { missed_on_the_last_day(_1).positive? }
    try(:coach_disagree) if chance(0.2)
    try(:decide) if chance(0.2)
    (@stories ||= []).each { |s| tell(s) if chance(0.3) }
    @stories.reject! { _1[:over] }
  end

  # A weekly lesson after the last day of the credit that pays for it, while others can still book with that credit.
  def start_story
    use = pick(CreditUse.where(status: "reserved").joins(:lesson, credit_batch: :package_purchase)
                        .where(lessons: { status: "confirmed", starts_at: (now + 3.days).. }).where.not(lessons: { recurring_series_id: nil })
                        .where(credit_batches: { source: "package", expires_on: now.to_date..(now.to_date + 3) })
                        .where("lessons.starts_at > credit_batches.expires_on + 3").includes(:lesson, :credit_batch).order(:created_at, :id).to_a) or return
    l = use.lesson
    return if @stories.to_a.any? { _1[:lesson].id == l.id } || @gone[l.payer_id]
    holiday_on({ lesson: l, batch: use.credit_batch, day: l.starts_at.in_time_zone.to_date, rounds: 1 + @r.rand(2) }.tap { (@stories ||= []) << _1 })
  end

  def holiday_on(s)
    a = call(:post, coach_user(coach_of(s[:lesson])), "coach/holidays", { starts_on: s[:day].iso8601, ends_on: s[:day].iso8601 })
    s[:holiday] = a.ok? && CoachHoliday.find_by(coach_profile_id: s[:lesson].coach_profile_id, starts_on: s[:day], ends_on: s[:day])
    s[:over] = true unless s[:holiday]
    s[:booked] = nil
  end

  def tell(s)
    l, batch = s[:lesson], s[:batch]
    return s[:over] = true if s[:day] <= now.to_date || @gone[l.payer_id] || @gone[coach_of(l).user_id]
    return if @bank.down
    return (holiday_on(s) if chance(0.2)) unless s[:holiday]
    # Before the last day is over: another lesson takes the hour, or a part of it.
    return (s[:booked] = true; book_with_it(l)) if s[:booked].nil? && batch.expires_on >= now.to_date
    return if batch.expires_on >= now.to_date

    # After it: the coach cancels a lesson that has the hour, and the hour that came back is booked again, or not.
    case @r.rand(4)
    when 0
      other = pick(Lesson.where(status: "confirmed", starts_at: now..).where.not(id: l.id).joins(credit_uses: :credit_batch)
                         .where(credit_uses: { status: "reserved" }).where("credit_batches.id = :b OR credit_batches.kept_from_id = :p", b: batch.id, p: batch.package_purchase_id).order(:starts_at, :id).distinct.to_a)
      coach_cancels(other, "other") if other
    when 1 then book_with_it(l) if CreditBatch.where(kept_from_id: batch.package_purchase_id, expires_on: now.to_date..).any? { _1.left_minutes.positive? }
    when 2 then take_off(s)
    end
  end

  # The coach didn't come to a lesson paid with such credit: the hour comes back too, and is booked again before HiCoach decides
  # that the lesson went ahead.
  def missed_on_expired_credit
    came_back = CreditBatch.where(source: "coach_cancelled", expires_on: now.to_date.., lesson_id: Lesson.where(status: "cancelled", ends_at: (now - 40.hours)..)
                           .joins(:cancellation).where(cancellations: { reason: "coach_no_show" }).select(:id)).order(:created_at, :id).select { _1.left_minutes.positive? }
    book_with_it(pick(came_back).lesson) if came_back.any? && chance(0.5)
    l = pick(running.joins(credit_uses: :credit_batch).where(credit_uses: { status: "reserved" }).where("credit_batches.expires_on < ?", now.to_date).distinct.to_a) or return
    call(:post, payer_of(l), "student/lessons/#{l.id}/no_show") if chance(0.7)
  end

  def book_with_it(l)
    minutes = pick([ 30, 60, 60, 90 ])
    at = free_time(coach_of(l), minutes, from: 5.days) or return
    call(:post, coach_user(coach_of(l)), "coach/lessons",
         { student: { learner_id: l.learner_id, payer_id: l.payer_id }, starts_at: iso(at), duration_minutes: minutes, repeats: false, sport_id: l.sport_id,
           place_chosen_by: "coach", **coach_place, court_booker: "coach" })
  end

  def take_off(s)
    a = call(:delete, coach_user(coach_of(s[:lesson])), "coach/holidays/#{s[:holiday].id}")
    return unless a.ok? || a.status == 404
    back = s[:lesson].reload.status == "confirmed"
    has = CreditUse.where(lesson_id: s[:lesson].id).where.not(status: "returned").sum(:minutes)
    @taken_off = (@taken_off || Hash.new(0)).tap { |h| h[!back ? "still off" : has.zero? ? "on again, no credit" : has < s[:lesson].duration_minutes ? "on again with part of it" : "on again with its credit"] += 1 }
    s[:holiday] = nil
    s[:over] = true if (s[:rounds] -= 1).zero? || !back
  end

  # HiCoach removes the coach with the most of such hours, taught and not (M246). The students disagree about the taught ones
  # first, and once the coach is gone staff decide for every other one of those students.
  def remove_a_coach
    return if @gone.value?(:removed)

    c = live_coaches.max_by { |x| [ missed_on_the_last_day(x), taught_with_one(x).size, came_back_with(x).sum(&:left_minutes), x.id ] } or return
    taught_with_one(c).each { |l| call(:post, payer_of(l), "student/lessons/#{l.id}/disagreement", { text: "Nobody came." }) }
    staff("remove a coach") { Admin::CoachRemovals.remove(c, reason: "Asked", by: @staff, now: now); @gone[c.user_id] = :removed }
    Disagreement.undecided.where(lesson_id: taught_with_one(c, asked: true).map(&:id)).order(:created_at, :id).each_slice(2) { |d, _| for_the_student(d) }
  end

  # Reports nobody has answered yet, about lessons whose credit runs out today or did: the hour comes back once the coach is gone
  # (M246, second part).
  def missed_on_the_last_day(coach)
    NoShowReport.waiting.joins(lesson: { credit_uses: :credit_batch }).where(lessons: { coach_profile_id: coach.id }, credit_uses: { status: %w[reserved used] })
                .where(credit_batches: { source: "package", expires_on: ..now.to_date }).distinct.count
  end

  def for_the_student(d)
    all = @bank.quietly { Disagreements::Decide.choices(d, now: now) }.map(&:last).grep(/\Arefunded/).max_by { _1[/\d+/].to_i } or return
    @facts[:nobody_books][d.id] = true
    staff("decide refunded") { Disagreements::Decide.new(d, choice: all, decision: "Nobody came.", by: @staff, now: now).call }
  end

  def taught_with_one(coach, asked: false)
    had = Lesson.where(coach_profile: coach, status: "completed", ends_at: (now - 47.hours)..now).where.not(payer_id: @gone.keys)
                .joins(credit_uses: :credit_batch).where(credit_uses: { status: "used" }).where.not(credit_batches: { kept_from_id: nil })
    (asked ? had : had.where.missing(:disagreement)).distinct.order(:starts_at, :id).to_a
  end

  def came_back_with(coach) = CreditBatch.where(coach_profile: coach, expires_on: now.to_date..).where.not(kept_from_id: nil).includes(:credit_uses)

  def report
    puts "HOLIDAYS taken off after the credit's last day: #{@taken_off.to_h}; #{CreditBatch.where(source: 'coach_cancelled').count} batches for 4 weeks, #{CreditUse.joins(:credit_batch).where(credit_batches: { source: 'coach_cancelled' }).where.not(status: 'returned').count} lessons with them"
    super
  end
end
Sim.prepend(LateHolidays)
