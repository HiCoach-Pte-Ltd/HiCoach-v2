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
# - Weekly lessons end, running or still waiting for an answer, and requests to move a lesson lapse.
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
  # Said where a lesson cancelled this way is listed. It doesn't say whose account: the lesson doesn't
  # keep that, and a student isn't told that a coach's account was switched off.
  SENTENCE = "Cancelled because the account was switched off. Nothing is charged.".freeze

  # What the account has now that switching it off closes.
  class Booked
    WAITING = %w[waiting_for_coach waiting_for_student].freeze

    def initialize(user, now:)
      @user = user
      @now = now
      @learner_ids = Learner.where(user_id: user.id).ids
      @coach_id = user.coach_profile&.id
    end

    def lessons = with(Lesson.where(status: Lesson::OPEN_STATUSES).where("starts_at > ?", @now))
    def series = with(RecurringSeries.where(status: [ "active", *WAITING ]))

    # Its places in group classes still to come, one being paid for or given from a waiting list too.
    def places
      theirs(GroupClassPlace.where(status: %w[confirmed paying giving]))
        .where(group_class_id: GroupClass.where(status: "open").where("starts_at > ?", @now).select(:id))
    end

    def members = theirs(GroupClassMember.confirmed)
    def waits = theirs(GroupClassWait.waiting)
    # A month of a weekly class it hasn't paid yet.
    def months = theirs(ClassMonth.open)

    # Group classes still to come that it teaches, or that its learner started (GroupClasses::GiveUp:
    # a class goes with the student who started it).
    def classes = started(GroupClass.where(status: "open").where("starts_at > ?", @now))
    def class_series = started(GroupClassSeries.where(status: "active"))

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

    def theirs(records) = records.where(payer_id: @user.id).or(records.where(learner_id: @learner_ids))
    def with(records) = theirs(records).or(records.where(coach_profile_id: @coach_id))
    def started(records) = records.where(coach_profile_id: @coach_id).or(records.where(started_by_id: @learner_ids))
  end

  # Closes it all. Admin::AccountSwitches runs it as the account is switched off, and the holds jobs
  # run it for a lesson or a class place that got past that (CardHoldsJob, ClassPaymentsJob). Safe to
  # run again: what is closed stays closed, and nobody is told twice.
  class Close
    def initialize(user, now:)
      @now = now
      @booked = Booked.new(user, now: now)
    end

    def call
      ActiveRecord::Base.transaction do
        lock_coaches
        close_lessons
        leave_classes
        close_classes
        @booked.renewing.update_all(auto_renew: false, updated_at: @now)
      end
    end

    # Every coach it touches, in one order. Inside a transaction, a coach's lock is held until that
    # transaction ends.
    def lock_coaches = CoachProfile.where(id: coach_ids).order(:id).each { |coach| CoachLock.with(coach) { } }

    private

    def coach_ids
      direct = [ @booked.lessons, @booked.series, @booked.classes, @booked.class_series ].flat_map { _1.distinct.pluck(:coach_profile_id) }
      direct + GroupClass.where(id: @booked.places.select(:group_class_id)).distinct.pluck(:coach_profile_id) +
        GroupClassSeries.where(id: @booked.members.select(:group_class_series_id)).distinct.pluck(:coach_profile_id)
    end

    def close_lessons
      people = [ :learner, :payer, { coach_profile: :user } ]
      lessons = @booked.lessons.includes(*people).order(:starts_at).to_a
      series = @booked.series.includes(*people).to_a
      lessons.each do |lesson|
        Cancellation.create!(lesson: lesson, reason: REASON, inside_window: @now > lesson.cancellation_window_closes_at, cancelled_at: @now)
        lesson.update!(status: "cancelled")
      end
      series.each { _1.update!(status: "cancelled") }
      # Nothing is left to move: one on a week that has started goes too.
      RescheduleRequest.where(status: "waiting")
                       .where(lesson_id: Lesson.where(id: lessons).or(Lesson.where(recurring_series_id: series)).select(:id))
                       .update_all(status: "lapsed", updated_at: @now)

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
      @booked.members.each { _1.update!(status: "cancelled", cancelled_at: @now) }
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
      @booked.class_series.each { _1.update!(status: "cancelled") }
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
