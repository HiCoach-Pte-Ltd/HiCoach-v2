# What switching an account off does to what it has booked (spec, "Accounts that are switched off";
# Joshua, 12 Dec 2026: "Charges should no longer be possible"). Identity::Access refuses anything
# new, and refuses the card where it would be held or charged (check_payer!). This closes what was
# there already, so nothing is left that would be charged or that can't happen:
#
# - Every lesson that hasn't started is cancelled with the reason account_switched_off: booked, asked
#   for, or sent as a link; where the account pays, is the learner's own login, or is the coach.
#   Nothing is charged, inside the cancellation window too. Reserved credit goes back to its batches
#   with the expiry it had (Credits::Settle), and the 5-minute jobs let the cards' holds go. Nobody
#   gets a penalty point, and it is no failed hold, so a weekly lesson gets no strike.
# - Weekly lessons end, running or still waiting for an answer. A request to move a lesson that was
#   still waiting is closed as "withdrawn": nobody missed it, so it doesn't count against the coach.
# - Its places in group classes are given up free, it leaves weekly classes and waiting lists, and a
#   month of a class not paid for yet is dropped. A group class it teaches, or that its learner
#   started, is cancelled for everyone, and nobody is charged.
# - Packages stop renewing by themselves: the ones it pays for, and its students' when it is a coach.
#
# The other side is told in the app only, once for each lesson and once for each weekly lesson
# (lesson_cancelled_account_off), and by the class notices there are (class_left, class_cancelled).
# Switching on again brings nothing back.
#
# A lesson that has started or ended isn't touched: Identity::Access.check_payer! keeps its card from
# being charged while the account is off (not_charged lists those for staff), and the charging job
# takes it up again once the account is switched on.
module SwitchedOff
  REASON = "account_switched_off".freeze
  NOTICE = "lesson_cancelled_account_off".freeze
  # Said to staff where a lesson cancelled this way is listed in the admin panel.
  SENTENCE = "Cancelled because the account was switched off. Nothing is charged.".freeze
  # Said to the student and to the coach, in every case (Claude's choice, 12 Dec 2026). It never says
  # whose account: a student who reads "the account" can take it as their own, and nobody is told that
  # someone else's account was switched off.
  LINE = "HiCoach cancelled this lesson. Nothing is charged.".freeze
  CLASS_LINE = "HiCoach cancelled this class. Nobody is charged.".freeze
  # In a list of lessons, where each has a few words.
  SHORT = "Cancelled by HiCoach".freeze

  # What the account has now that switching it off closes. coaches: only what it has with these
  # coaches (ids), for Close, which changes nothing of a coach whose lock it doesn't hold.
  class Booked
    WAITING = %w[waiting_for_coach waiting_for_student].freeze

    def initialize(user, now:, coaches: nil)
      @user = user
      @now = now
      @coaches = coaches
      @learner_ids = Learner.where(user_id: user.id).ids
      @coach_id = user.coach_profile&.id
    end

    def lessons = with(of_coaches(Lesson.where(status: Lesson::OPEN_STATUSES).where("starts_at > ?", @now)))
    def series = with(of_coaches(RecurringSeries.where(status: [ "active", *WAITING ])))

    # Its places in group classes still to come, one being paid for or given from a waiting list too.
    def places
      theirs(GroupClassPlace.where(status: %w[confirmed paying giving]))
        .where(group_class_id: of_coaches(GroupClass.where(status: "open").where("starts_at > ?", @now)).select(:id))
    end

    def members = in_weekly(theirs(GroupClassMember.confirmed))
    def waits
      waits = theirs(GroupClassWait.waiting)
      return waits unless @coaches

      waits.where(group_class_id: of_coaches(GroupClass.all).select(:id)).or(in_weekly(waits))
    end
    # A month of a weekly class it hasn't paid yet.
    def months = in_weekly(theirs(ClassMonth.open))

    # Group classes still to come that it teaches, or that its learner started (GroupClasses::GiveUp:
    # a class goes with the student who started it).
    def classes = started(of_coaches(GroupClass.where(status: "open").where("starts_at > ?", @now)))
    def class_series = started(of_coaches(GroupClassSeries.where(status: "active")))

    def renewing
      packages = PackagePurchase.where(auto_renew: true)
      packages.where(payer_id: @user.id).or(packages.where(coach_profile_id: @coach_id))
    end

    # How many of each switching off closes. waiting: bookings and weekly requests the coach hasn't
    # answered, and lesson links nobody has confirmed (a weekly one counts once).
    def counts
      waiting = lessons.where(status: WAITING, recurring_series_id: nil).count + series.where(status: WAITING).count
      { lessons: lessons.where(status: "confirmed").count, weekly: series.where(status: "active").count, waiting: waiting,
        places: places.count, classes: classes.count }
    end

    # For staff, before they confirm: "This cancels 3 upcoming lessons and ends 1 weekly lesson.
    # Nothing is charged."
    def line
      n = counts
      parts = [ ("cancels #{some(n[:lessons], 'upcoming lesson')}" if n[:lessons].positive?),
                ("ends #{some(n[:weekly], 'weekly lesson')}" if n[:weekly].positive?),
                ("closes #{n[:waiting]} #{n[:waiting] == 1 ? 'request or lesson link' : 'requests or lesson links'} still waiting for an answer" if n[:waiting].positive?),
                ("gives up #{some(n[:places], 'class place')}" if n[:places].positive?),
                ("cancels #{some(n[:classes], 'group class')}" if n[:classes].positive?) ].compact
      return "Nothing is booked, so nothing is cancelled." if parts.empty?

      "This #{parts.to_sentence}. Nothing is charged."
    end

    private

    def some(count, word) = "#{count} #{word.pluralize(count)}"

    def of_coaches(records) = @coaches ? records.where(coach_profile_id: @coaches) : records
    def in_weekly(records) = @coaches ? records.where(group_class_series_id: of_coaches(GroupClassSeries.all).select(:id)) : records
    def theirs(records) = records.where(payer_id: @user.id).or(records.where(learner_id: @learner_ids))
    def with(records) = theirs(records).or(records.where(coach_profile_id: @coach_id))
    def started(records) = records.where(coach_profile_id: @coach_id).or(records.where(started_by_id: @learner_ids))
  end

  # Closes what a switched-off account still has, for the jobs that find a lesson, a class place or a
  # month that got past the switching off (CardHoldsJob, ClassPaymentsJob, GroupClasses::Subscriptions),
  # and once more after the switching off itself (Admin::AccountSwitches). True when the account is
  # off, as the database has it now, so the caller leaves it alone. An account that can't be closed
  # (a record that breaks a rule) is reported and doesn't stop the caller's run for the others.
  def self.sweep(user, now:)
    return false unless Identity::Access.refused_now?(user)

    Close.new(user, now: now).call
    true
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { switched_off_user_id: user.id })
    true
  end

  # Closes it all. Admin::AccountSwitches runs it as the account is switched off, and sweep runs it
  # for what got past that. Safe to run again: what is closed stays closed, and nobody is told twice.
  #
  # Locks: every coach it touches is locked first, in one order, and it changes only what the account
  # has with those coaches. Admin::AccountSwitches takes these locks (lock_coaches) before it locks
  # the login's row, and no coach's lock is taken after that: a coach who is booked in the moment
  # between is left for the next run (sweep).
  #
  # Its own writes skip validations (write), as switching off does for the login's row: a record that
  # breaks some newer rule, one moved from v1 say, is closed all the same. What follows a change of
  # status still runs (credit goes back, the step is recorded).
  class Close
    def initialize(user, now:)
      @user = user
      @now = now
      @booked = Booked.new(user, now: now)
    end

    def call
      ActiveRecord::Base.transaction do
        lock_coaches unless @locked
        close_lessons
        leave_classes
        close_classes
        @booked.renewing.update_all(auto_renew: false, updated_at: @now)
      end
    end

    # Inside a transaction, a coach's lock is held until that transaction ends.
    def lock_coaches
      @locked = coach_ids.uniq
      CoachProfile.where(id: @locked).order(:id).each { |coach| CoachLock.with(coach) { } }
      @booked = Booked.new(@user, now: @now, coaches: @locked)
    end

    private

    def write(record, **attributes)
      record.assign_attributes(attributes)
      record.save!(validate: false)
    end

    # The coach of everything the account has: a place on a waiting list and a month not paid yet too.
    def coach_ids
      direct = [ @booked.lessons, @booked.series, @booked.classes, @booked.class_series ].flat_map { _1.distinct.pluck(:coach_profile_id) }
      classes = [ @booked.places, @booked.waits ].flat_map { _1.distinct.pluck(:group_class_id) }
      weekly = [ @booked.members, @booked.waits, @booked.months ].flat_map { _1.distinct.pluck(:group_class_series_id) }
      direct + GroupClass.where(id: classes).pluck(:coach_profile_id) + GroupClassSeries.where(id: weekly).pluck(:coach_profile_id)
    end

    def close_lessons
      people = [ :learner, :payer, { coach_profile: :user } ]
      lessons = @booked.lessons.includes(*people).order(:starts_at).to_a
      series = @booked.series.includes(*people).to_a
      lessons.each do |lesson|
        Cancellation.create!(lesson: lesson, reason: REASON, inside_window: @now > lesson.cancellation_window_closes_at, cancelled_at: @now)
        write(lesson, status: "cancelled")
      end
      series.each { write(_1, status: "cancelled") }
      # Nothing is left to move: one on a week that has started goes too. "withdrawn", not "lapsed":
      # nobody failed to answer, and staff's response times count a lapsed one as missed by the coach.
      RescheduleRequest.where(status: "waiting")
                       .where(lesson_id: Lesson.where(id: lessons).or(Lesson.where(recurring_series_id: series)).select(:id))
                       .update_all(status: "withdrawn", updated_at: @now)

      weeks = lessons.group_by(&:recurring_series_id)
      series.each { tell(weeks.delete(_1.id) || [], _1) }
      weeks.values.flatten.each { tell([ _1 ], nil) }
    end

    # The coach and the one who pays, whichever of them still has an account to read it in.
    def tell(lessons, series)
      about = series || lessons.first
      starts_at = lessons.first&.starts_at || series.first_starts_at
      data = { starts_at: starts_at.in_time_zone.iso8601, weekly: !series.nil?, learner_name: about.learner.name,
               coach_name: about.coach_profile.user.name,
               lessons: lessons.map { { starts_at: _1.starts_at.in_time_zone.iso8601, ends_at: _1.ends_at.in_time_zone.iso8601 } } }
      [ about.coach_profile.user, about.payer ].compact.uniq.reject { Identity::Access.refused?(_1) }.each do |user|
        Notify.record(user: user, kind: NOTICE, lesson: (lessons.first unless series), series: series, data: data)
      end
    end

    def leave_classes
      places = @booked.places.includes(:learner, :payer, group_class: { coach_profile: :user }).to_a
      places.each { GroupClasses::LateCancel.give_up(_1, now: @now, free: true) }
      @booked.months.find_each { GroupClasses::PayMonth.fail!(_1, "stopped") }
      @booked.members.each { write(_1, status: "cancelled", cancelled_at: @now) }
      @booked.waits.finish!("left", now: @now)
      # The coach is told once for each class, or weekly class, each learner leaves.
      places.group_by { [ _1.group_class.group_class_series_id || _1.group_class_id, _1.learner_id ] }.each_value { tell_left(_1.first) }
    end

    def tell_left(place)
      group_class = place.group_class
      coach = group_class.coach_profile.user
      return if Identity::Access.refused?(coach)

      Notify.record(user: coach, kind: "class_left",
                    data: { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
                            learner_name: place.learner.name, payer_name: place.payer.name, every_week: group_class.weekly?,
                            joined: group_class.joined, capacity: group_class.capacity, account_switched_off: true })
    end

    # GroupClasses::Close tells each student with a place once for a class, or for a weekly class.
    def close_classes
      classes = @booked.classes.to_a
      @booked.class_series.each { write(_1, status: "cancelled") }
      classes.group_by { _1.group_class_series_id || _1.id }.each_value do |weeks|
        GroupClasses::Close.call(weeks, reason: REASON, now: @now, every_week: weeks.first.weekly?)
      end
    end
  end

  # What a switched-off account pays for that went ahead, or was cancelled late, and isn't charged
  # while it is off, for staff: [{ starts_at, what, cents, lesson }], soonest first. Once the account is
  # switched on again the jobs charge these as they charge any other (CardChargesJob, ClassPaymentsJob).
  def self.not_charged(user, now:)
    return [] unless Payments.on?

    held = CardPayment.where(status: "held").for_lessons.select(:lesson_id)
    lessons = Lesson.where(payer: user, status: "confirmed", ends_at: ..now).to_a +
              Lesson.where(payer: user, status: "cancelled", id: held).includes(:cancellation).select { _1.cancellation&.charged? }
    places = GroupClassPlace.paid_for.where(payer: user, monthly: false).includes(:group_class)
                            .where(group_class_id: GroupClass.where(status: "open", settled_at: nil, ends_at: ..now).select(:id))
                            .reject { _1.card_payments.exists?(status: "charged") || _1.unpaid_charge }
    rows = lessons.map do |lesson|
      { starts_at: lesson.starts_at, what: lesson.status == "cancelled" ? "Lesson cancelled late" : "Lesson taught",
        cents: Lessons::Payment.new(lesson, now: now).card_cents, lesson: lesson }
    end
    rows += places.map { { starts_at: _1.group_class.starts_at, what: "Group class", cents: GroupClasses::Price.place_cents(_1) } }
    rows.select { _1[:cents].positive? }.sort_by { _1[:starts_at] }
  end
end
