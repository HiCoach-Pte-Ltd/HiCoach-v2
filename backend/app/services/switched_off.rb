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
# A coach's students are told, on the phone too, of a package that won't renew (package_renewal_off).
# Someone whose card was charged early for a lesson link they hadn't accepted yet is told that it is credit now
# (link_money_back), on the phone too.
# Switching on again brings nothing back.
#
# The account is switched off first, on its own, and this closing follows (Recommended: Claude's
# choice, 12 Dec 2026). If part of it can't be done, the account stays off, the rest is closed, the
# failure is reported and LapseRequestsJob tries again every minute (sweep). Staff read what is still
# open on the Account card (Booked#left_line). No card is held or charged meanwhile: check_payer!
# guards every path to a card, whatever is still open.
#
# A lesson that has started or ended isn't touched: Identity::Access.check_payer! keeps its card from
# being charged while the account is off (not_charged lists those for staff), and the charging job
# takes it up again once the account is switched on. Staff can have HiCoach pay its coach meanwhile
# (cover).
module SwitchedOff
  REASON = "account_switched_off".freeze
  NOTICE = "lesson_cancelled_account_off".freeze
  # Said to staff where a lesson cancelled this way is listed in the admin panel.
  SENTENCE = "Cancelled because the account was switched off. Nothing is charged.".freeze
  # The same for staff, and for the coach, of a lesson whose money had been taken already and came back as credit (Payments::TakenEarly.came_back?).
  SENTENCE_ONLY = "Cancelled because the account was switched off.".freeze
  CANCELLED = "HiCoach cancelled this lesson.".freeze
  # Said to the student and to the coach, in every case (Claude's choice, 12 Dec 2026). It never says
  # whose account: a student who reads "the account" can take it as their own, and nobody is told that
  # someone else's account was switched off.
  LINE = "HiCoach cancelled this lesson. Nothing is charged.".freeze
  CLASS_LINE = "HiCoach cancelled this class. Nobody is charged.".freeze
  # In a list of lessons, where each has a few words.
  SHORT = "Cancelled by HiCoach".freeze

  # What an account has now that switching it off closes. users: one login, or several (their ids),
  # for the job that closes what the switched-off accounts still have.
  class Booked
    WAITING = %w[waiting_for_coach waiting_for_student].freeze
    OPEN_SERIES = [ "active", *WAITING ].freeze
    OPEN_PLACES = %w[confirmed paying giving].freeze
    DOES = [ "cancels", "ends", "closes", "gives up" ].freeze
    DID = [ "cancelled", "ended", "closed", "gave up" ].freeze
    private_constant :DOES, :DID

    def initialize(users, now:)
      @users = users
      @now = now
      @learner_ids = Learner.where(user_id: users).ids
      @coach_ids = CoachProfile.where(user_id: users).ids
    end

    def lessons = with(Lesson.where(status: Lesson::OPEN_STATUSES).where("starts_at > ?", @now))
    def series = with(RecurringSeries.where(status: OPEN_SERIES))

    # Its places in group classes still to come, one being paid for or given from a waiting list too.
    def places
      theirs(GroupClassPlace.where(status: OPEN_PLACES))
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
      packages.where(payer_id: @users).or(packages.where(coach_profile_id: @coach_ids))
    end

    # How many of each switching off closes. waiting: bookings and weekly requests the coach hasn't
    # answered, and lesson links nobody has confirmed (a weekly one counts once).
    def counts
      @counts ||= begin
        waiting = lessons.where(status: WAITING, recurring_series_id: nil).count + series.where(status: WAITING).count
        { lessons: lessons.where(status: "confirmed").count, weekly: series.where(status: "active").count, waiting: waiting,
          places: places.count, classes: classes.count }
      end
    end

    def none? = parts.empty?

    # What a page showed, to send along with its form: "3,1,0,2,0".
    def shown = counts.values.join(",")

    # Refuses a press on an older page when more of anything is booked now than it said (shown). Less is no reason to
    # wait: a lesson that started since isn't cancelled.
    def refuse_more_than!(shown)
      more = counts.values.zip(shown.to_s.split(",")).any? { |now, was| now > was.to_i }
      return if shown.nil? || !more

      raise Admin::Refused, "Nothing was done: more is booked than when you opened this page. #{line} Check it below, then press again."
    end

    # For staff, afterwards: "This cancelled 3 upcoming lessons and ended 1 weekly lesson." What is still open is left out.
    # Nil when nothing was.
    def done_line
      left = Booked.new(@users, now: @now).counts
      did = parts(counts.to_h { |kind, count| [ kind, [ count - left[kind], 0 ].max ] }, DID)
      "This #{did.map { _1.join(' ') }.to_sentence}." if did.any?
    end

    # For staff, before they confirm: "This cancels 3 upcoming lessons and ends 1 weekly lesson.
    # Nothing is charged."
    def line
      return "Nothing is booked, so nothing is cancelled." if none?

      "This #{parts.map { _1.join(' ') }.to_sentence}. Nothing is charged."
    end

    # For staff, once the account is off, while something it had is still open: "Not cancelled yet:
    # 1 upcoming lesson and 1 class place. HiCoach keeps trying; look again in a few minutes." Nil
    # when nothing is left.
    def left_line
      left = parts.map(&:last) + quiet_parts
      "Not cancelled yet: #{left.to_sentence}. HiCoach keeps trying; look again in a few minutes." if left.any?
    end

    private

    # What switching off does to each kind there is some of, and how many: [ "cancels", "3 upcoming lessons" ].
    def parts(n = counts, verbs = DOES)
      waiting = "#{n[:waiting]} #{n[:waiting] == 1 ? 'request or lesson link' : 'requests or lesson links'} still waiting for an answer"
      cancels, ends, closes, gives_up = verbs
      [ [ cancels, some(n[:lessons], "upcoming lesson"), n[:lessons] ], [ ends, some(n[:weekly], "weekly lesson"), n[:weekly] ],
        [ closes, waiting, n[:waiting] ], [ gives_up, some(n[:places], "class place"), n[:places] ],
        [ cancels, some(n[:classes], "group class"), n[:classes] ] ].select { _1.last.positive? }.map { _1.first(2) }
    end

    # What switching off also ends, but line doesn't list before staff confirm: with nothing else left it
    # would read as if all was closed.
    def quiet_parts
      renews = renewing.count
      [ [ members.count, "weekly class membership" ], [ waits.count, "waiting list place" ], [ class_series.count, "weekly class" ] ]
        .filter_map { |count, word| some(count, word) if count.positive? } +
        [ ("#{renews} #{renews == 1 ? 'package that still renews by itself' : 'packages that still renew by themselves'}" if renews.positive?) ].compact
    end

    def some(count, word) = "#{count} #{word.pluralize(count)}"

    def theirs(records) = records.where(payer_id: @users).or(records.where(learner_id: @learner_ids))
    def with(records) = theirs(records).or(records.where(coach_profile_id: @coach_ids))
    def started(records) = records.where(coach_profile_id: @coach_ids).or(records.where(started_by_id: @learner_ids))
  end

  # Closes what the switched-off accounts still have: LapseRequestsJob runs it every minute. Something
  # can be left after the switching off itself: a booking that was going through at that moment, or a
  # record that couldn't be closed then. One small query when no account is switched off, and about
  # ten for all of them together when some are. Then give_back, one more.
  # shortcut: the id of every switched-off account goes into each of those queries; when they are
  # thousands, mark the accounts that have nothing left to close and leave them out.
  def self.sweep(now:)
    off = Identity::Access.shut.ids
    close(off, now: now) if off.any?
    give_back(now)
  end

  # Credit still reserved by a lesson cancelled this way goes back. A lesson closed in the usual way
  # never has any; one cancelled as a last resort has, when giving it back failed then (Close#force).
  # It is tried at every sweep until it is done, whether the account is still off or not, and a
  # failure is reported. One small query a run.
  def self.give_back(now)
    lessons = Lesson.where(status: "cancelled", id: Cancellation.where(reason: REASON).select(:lesson_id))
    lessons.where(id: CreditUse.where(status: "reserved").select(:lesson_id)).find_each do |lesson|
      CoachLock.with(lesson.coach_profile) { Credits::Settle.new(lesson, now: now).call }
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { switched_off_not_closed: "credit of Lesson #{lesson.id}" })
    end
  end

  # What follows shutting an account, once the shutting itself is saved (Admin::AccountSwitches.off,
  # Identity::CloseAccount). An app that has a chat open is cut off now; everything else is refused at
  # its next request. If that can't be done it is reported, and the closing still runs: what the
  # account has booked is closed, each record on its own. What can't be closed, or is booked in
  # this very moment, is closed by the sweep that runs every minute.
  def self.follow(user, now:)
    begin
      Chat::Live.cut(user)
    rescue StandardError => e
      Rails.error.report(e, handled: true)
    end
    close(user, now: now)
  end

  # Closes what these accounts have (Close). True when all of it is closed. It never raises: what
  # couldn't be closed is reported, the accounts stay off, and the next sweep tries again.
  def self.close(users, now:)
    Close.new(users, now: now).call
  rescue StandardError => e
    Rails.error.report(e, handled: true, context: { switched_off_not_closed: "all of it" })
    false
  end

  # Closes it all, one record at a time: each lesson, weekly lesson, class place and class in a
  # transaction of its own, under its coach's lock. So one record that can't be closed never keeps
  # the others open, and no two locks are ever held together. Admin::AccountSwitches runs it once the
  # account is off, and sweep runs it for what is left. Safe to run again, and by two at once: under
  # the lock each record is read again, what is closed stays closed, and nobody is told twice. An
  # account switched on again meanwhile keeps what isn't closed yet (off?).
  #
  # Its own writes skip validations (write), as switching off does for the login's row: a record that
  # breaks some newer rule, one moved from v1 say, is closed all the same. What follows a change of
  # status still runs (credit goes back, the step is recorded).
  #
  # What still can't be closed is reported once for each run, with every record it was, and tried
  # again by the next sweep. A lesson is not left to go ahead meanwhile (force).
  class Close
    def initialize(users, now:)
      @now = now
      @booked = Booked.new(users, now: now)
      @failed = []
    end

    # True when everything was closed.
    def call
      close_weekly
      close_lessons
      leave_classes
      close_classes
      one("packages") { stop_renewing }
      report
      @failed.empty?
    end

    private

    # One piece of the closing, all or nothing: in a transaction of its own under the coach's lock
    # when it changes what a coach has. What it returns, or nil when it couldn't be done: that is kept
    # for the report.
    def one(record, coach = nil)
      coach ? CoachLock.with(coach) { yield } : yield
    rescue StandardError => e
      @failed << [ record, e ]
      nil
    end

    def report
      return if @failed.empty?

      records = @failed.map { |record, _| record.respond_to?(:id) ? "#{record.class.name} #{record.id}" : record }.uniq
      Rails.error.report(@failed.first.last, handled: true, context: { switched_off_not_closed: records })
    end

    def write(record, **attributes)
      record.assign_attributes(attributes)
      record.save!(validate: false)
    end

    # Asked again under the coach's lock, of the same people Booked finds the record by: is one of
    # their accounts off now? An account switched on again since this closing began keeps what it
    # has, and what it books from then on.
    def off?(record)
      people =
        case record
        when Lesson, RecurringSeries then [ record.payer_id, record.learner.user_id, record.coach_profile.user_id ]
        when GroupClass, GroupClassSeries then [ record.coach_profile.user_id, record.started_by&.user_id ]
        else [ record.payer_id, record.learner.user_id ]
        end
      User.uncached { Identity::Access.shut.exists?(id: people.compact) }
    end

    # A weekly lesson with its weeks still to come, and the other side is told once for all of them.
    def close_weekly
      @booked.series.each do |series|
        one(series, series.coach_profile) do
          next unless Booked::OPEN_SERIES.include?(series.reload.status) && off?(series)

          weeks = @booked.lessons.where(recurring_series_id: series.id).order(:starts_at).to_a
          paid = LessonLinks::MoneyBack.waiting(weeks)
          weeks.each { cancel(_1) }
          write(series, status: "cancelled")
          # One on a week that has started goes too: nothing is left to move.
          withdraw_moves(Lesson.where(recurring_series_id: series.id))
          tell(weeks, series, paid)
        end
      end
    end

    # Every other lesson, and a week of a weekly lesson that couldn't be closed with it.
    def close_lessons
      @booked.lessons.order(:starts_at).each do |lesson|
        closed = one(lesson, lesson.coach_profile) do
          if open?(lesson)
            paid = LessonLinks::MoneyBack.waiting([ lesson ])
            cancel(lesson)
            withdraw_moves(Lesson.where(id: lesson.id))
            tell([ lesson ], nil, paid)
          end
          true
        end
        force(lesson) if !closed && @now >= Payments::PlaceHold.deadline(lesson)
      end
    end

    # Read again under the coach's lock: still open, still to come, and still of an account that is off. Not a request
    # whose card was declined meanwhile, which removed it (Requests::BookingHolds.undo).
    def open?(lesson)
      return false if lesson.status == "waiting_for_coach" && !Lesson.exists?(lesson.id)

      Lesson::OPEN_STATUSES.include?(lesson.reload.status) && lesson.starts_at > @now && off?(lesson)
    end

    def cancel(lesson)
      Cancellation.create!(lesson: lesson, reason: REASON, inside_window: @now > lesson.cancellation_window_closes_at, cancelled_at: @now)
      write(lesson, status: "cancelled")
    end

    # "withdrawn", not "lapsed": nobody failed to answer, and staff's response times count a lapsed
    # one as missed by the coach.
    def withdraw_moves(lessons)
      RescheduleRequest.where(status: "waiting", lesson_id: lessons.select(:id)).update_all(status: "withdrawn", updated_at: @now)
    end

    # The last resort for a lesson that can't be closed as the others are (a record that breaks a
    # rule), from the time it would need its money held (Payments::PlaceHold.deadline, normally 24
    # hours before it starts): no lesson of an account that is off goes ahead. Its status and its
    # cancellation are written straight to the database, so nothing that follows a cancellation can
    # stop it, and a move still waiting is withdrawn. Then what follows is done, each part if it can
    # be: the reserved credit goes back (if it can't, every sweep tries again: SwitchedOff.give_back),
    # the step is recorded, the other side is told. The report names the lesson and what couldn't be done.
    def force(lesson)
      coach = lesson.coach_profile
      paid = []
      forced = one(lesson, coach) do
        next unless open?(lesson)

        paid = LessonLinks::MoneyBack.waiting([ lesson ])
        Cancellation.upsert({ lesson_id: lesson.id, reason: REASON, inside_window: @now > lesson.cancellation_window_closes_at,
                              cancelled_at: @now }, unique_by: :lesson_id)
        lesson.update_columns(status: "cancelled", updated_at: @now)
        withdraw_moves(Lesson.where(id: lesson.id))
      end
      return unless forced

      one(lesson, coach) { Credits::Settle.new(lesson.reload, now: @now).call }
      one(lesson, coach) { PromoCodes::Uses.settle(lesson.reload, now: @now) }
      one(lesson, coach) { LessonEvent.record!(lesson, "cancelled", at: @now, user: nil, data: { reason: REASON }) }
      one(lesson, coach) { tell([ lesson ], nil, paid) }
    end

    # The coach and the one who pays, whichever of them still has an account to read it in. paid: the money that was
    # taken early for these lessons (Payments::TakenEarly) and is credit now. The payer's notice says it of theirs: for a
    # weekly lesson with line, for one lesson Push::Words adds it. Anyone else whose card paid gets a notice of it: a new
    # student's lesson link has no payer yet.
    def tell(lessons, series, paid)
      about = series || lessons.first
      starts_at = lessons.first&.starts_at || series.first_starts_at
      data = { starts_at: starts_at.in_time_zone.iso8601, weekly: !series.nil?, learner_name: about.learner.name,
               coach_name: about.coach_profile.user.name,
               lessons: lessons.map { { starts_at: _1.starts_at.in_time_zone.iso8601, ends_at: _1.ends_at.in_time_zone.iso8601 } } }
      theirs, others = paid.partition { _1.payer_id == about.payer_id }
      line = theirs.select { series && _1.reload.status == "credited" }.map { Payments::TakenEarly.came_back_line(_1) }
      line += lessons.select { series && _1.old_app_money_back? }.map { Copy.old_app_money_back("The lesson on #{Copy.day(_1.starts_at)}") }
      line = line.join(" ").presence
      [ about.coach_profile.user, about.payer ].compact.uniq.reject { Identity::Access.refused?(_1) }.each do |user|
        Notify.record(user: user, kind: NOTICE, lesson: (lessons.first unless series), series: series,
                      data: { **data, line: (line if user == about.payer) }.compact)
      end
      LessonLinks::MoneyBack.tell(others)
      child = OtherParents::Child.new(learner: about.learner, payer: about.payer, coach: about.coach_profile, times: [ starts_at ])
      OtherParents.tell("cancelled", [ child ], lesson: (lessons.first unless series), series: series, weekly: !series.nil? || nil)
    end

    def leave_classes
      # The coach is told once for each class, or weekly class, each learner leaves.
      places = @booked.places.includes(:learner, :payer, group_class: { coach_profile: :user }).to_a
      places.group_by { [ _1.group_class.group_class_series_id || _1.group_class_id, _1.learner_id ] }.each_value do |mine|
        one(mine.first, mine.first.group_class.coach_profile) do
          mine = mine.select { Booked::OPEN_PLACES.include?(_1.reload.status) && off?(_1) }
          mine.each { GroupClasses::LateCancel.give_up(_1, now: @now, free: true) }
          next if mine.empty?

          tell_left(mine.first)
          OtherParents.tell_of_class("cancelled", mine.first.group_class,
                                     mine.map { OtherParents.place(_1.group_class, learner: _1.learner, payer: _1.payer) },
                                     weekly: mine.first.group_class.weekly? || nil)
        end
      end
      @booked.months.each { stop(_1) }
      @booked.members.includes(:group_class_series).each do |member|
        one(member, member.group_class_series.coach_profile) do
          write(member, status: "cancelled", cancelled_at: @now) if member.reload.status == "confirmed" && off?(member)
        end
      end
      @booked.waits.includes(:group_class).each do |wait|
        one(wait, wait.group_class.coach_profile) { GroupClassWait.where(id: wait.id).finish!("left", now: @now) if off?(wait) }
      end
    end

    # A month not paid for yet is dropped. Its payment is let go at Airwallex after the coach's lock
    # is free again, not while it is held.
    def stop(month)
      stopped = one(month, month.coach_profile) do
        next unless month.reload.open? && off?(month)

        GroupClasses::PayMonth.fail!(month, "stopped", let_go: false)
        true
      end
      GroupClasses::PayMonth.release(month.intent_id) if stopped
    end

    # The accounts are read as the packages are locked: a package of one that is on again keeps renewing.
    def stop_renewing
      shut = Identity::Access.shut.select(:id)
      packages = @booked.renewing
      packages = packages.where(payer_id: shut).or(packages.where(coach_profile_id: CoachProfile.where(user_id: shut).select(:id)))
      stopped = PackagePurchase.transaction do
        packages.lock.pluck(:id).tap { |ids| PackagePurchase.where(id: ids).update_all(auto_renew: false, updated_at: @now) }
      end
      PackagePurchase.where(id: stopped).includes(:package, :credit_batch, :card_disputes, :payer, :sport, coach_profile: :user).find_each do |purchase|
        one(purchase) { tell_not_renewing(purchase) }
      end
    end

    # Only of one that would have renewed. The words don't say that the coach's account was switched off.
    def tell_not_renewing(purchase)
      return if Identity::Access.refused?(purchase.payer) || !Packages::Renew.switchable?(purchase, now: @now)

      Notify.record(user: purchase.payer, kind: "package_renewal_off",
                    data: { purchase_id: purchase.id, coach_name: purchase.coach_profile.user.name, hours: purchase.hours, sport_name: purchase.sport.name })
    end

    def tell_left(place)
      group_class = place.group_class
      coach = group_class.coach_profile.user
      return if Identity::Access.refused?(coach)

      Notify.record(user: coach, kind: "class_left",
                    data: { group_class_id: group_class.id, title: group_class.shown_title, starts_at: group_class.starts_at.in_time_zone.iso8601,
                            learner_name: place.learner.name, payer_name: place.payer.name, every_week: group_class.weekly?,
                            joined: group_class.joined, capacity: group_class.capacity, account_switched_off: true,
                            # The class goes with the student who started it (close_classes).
                            for_everyone: (true if off?(group_class)) })
    end

    # GroupClasses::Close tells each student with a place once for a class, or for a weekly class, and
    # leaves alone a class that is no longer open.
    def close_classes
      @booked.class_series.each { |weekly| one(weekly, weekly.coach_profile) { write(weekly, status: "cancelled") if off?(weekly) } }
      @booked.classes.to_a.group_by { _1.group_class_series_id || _1.id }.each_value do |weeks|
        one(weeks.first, weeks.first.coach_profile) do
          next unless off?(weeks.first)

          GroupClasses::Close.call(weeks.each(&:reload), reason: REASON, now: @now, every_week: weeks.first.weekly?)
        end
      end
    end
  end

  # What a switched-off account pays for that went ahead, or was cancelled late, and isn't charged
  # while it is off, for staff: [{ starts_at, what, cents, lesson, subject }], soonest first (subject:
  # the lesson, or the place in a class). Once the account is switched on again the jobs charge these as
  # they charge any other (CardChargesJob, ClassPaymentsJob). One HiCoach covered (cover) is owed instead.
  # A lesson taught is listed for what is left once credit the payer got since is used, as cover uses it first.
  def self.not_charged(user, now:)
    waiting(user, now: now) { Credits::Settle.would_hold(_1, now: now) if _1.status == "confirmed" }
  end

  # The same as the lessons stand. The block: the minutes of credit to count for one, nil for what it has.
  def self.waiting(user, now:)
    return [] unless Payments.on?

    lessons = Lesson.where(payer: user, status: "confirmed", ends_at: ..now).to_a +
              Payments::Charge.still_to_charge(payer: user, now: now)
    # Money taken early pays for its lesson with the account off too, within minutes (Payments::Charge#keep).
    lessons.reject! { Payments::TakenEarly.waiting(_1) }
    places = class_places_to_charge(now).where(payer: user).includes(:no_show_report, :disagreement, group_class: :accepted_no_shows)
                            .reject { _1.card_payments.exists?(status: "charged") || _1.unpaid_charge || (_1.group_class.settled_at.nil? && GroupClasses::WasHeld.unknown?(_1.group_class)) }
    rows = lessons.map do |lesson|
      { starts_at: lesson.starts_at, what: lesson.status == "cancelled" ? "Lesson cancelled late" : "Lesson taught",
        cents: Lessons::Payment.new(lesson, now: now, credit: (yield lesson if block_given?)).card_cents, lesson: lesson, subject: lesson }
    end
    rows += places.map { { starts_at: _1.group_class.starts_at, what: "Group class", cents: GroupClasses::Price.place_cents(_1), subject: _1 } }
    rows.select { _1[:cents].positive? }.sort_by { _1[:starts_at] }
  end
  private_class_method :waiting

  # Those of these logins that not_charged may list something for, so a page about many accounts asks
  # about few.
  def self.not_charged_payers(users, now:)
    return User.none unless Payments.on?

    theirs = { payer_id: users.select(:id) }
    users.where(id: Lesson.where(status: "confirmed", ends_at: ..now, **theirs).select(:payer_id))
         .or(users.where(id: Payments::Charge.cancellations_owed.where(**theirs).select(:payer_id)))
         .or(users.where(id: class_places_to_charge(now).where(**theirs).select(:payer_id)))
  end

  # Places of classes that ended and aren't settled, and those HiCoach decided since are charged after all.
  def self.class_places_to_charge(now)
    ended = GroupClass.where(status: "open", settled_at: nil, ends_at: ..now)
    GroupClassPlace.where(id: GroupClassPlace.paid_for.where(monthly: false, group_class_id: ended.select(:id)).select(:id))
                   .or(GroupClassPlace.where(id: GroupClassPlace.to_charge_after_all.select(:id)))
  end
  private_class_method :class_places_to_charge

  # Staff named to approve payouts have HiCoach pay the coach now for something not_charged lists: a
  # lesson taught, a late cancellation or a place in a group class (Recommended: Claude's choice,
  # 12 Dec 2026). It is settled as the charging jobs settle it, except that the card isn't tried: a
  # lesson taught uses its credit and becomes completed, and the card part is recorded as owed
  # (UnpaidCharge, reason REASON). HiCoach then covers it (Payments::Unpaid.cover): the coach earns
  # what a charge would have given them, once. The payer still owes the whole card part and is told
  # nothing while the account is off. Once it is on again they can't book until it is paid: a hold
  # still there is taken by the 5-minute jobs, or they pay on "Your card". That money is HiCoach's.
  # Returns the UnpaidCharge. Raises Admin::Refused.
  #
  # One transaction under the coach's lock, as the account's other closing is. The payer's row is
  # read under a share lock, so the account can't be switched on until this is done and the
  # charging job can't take the hold meanwhile. No call to Airwallex is made.
  def self.cover(subject, by:, now:)
    Payments::Unpaid.approver!(by)
    place = subject.is_a?(GroupClassPlace)
    what = place ? "class place" : "lesson"
    charge = CoachLock.with(place ? subject.group_class.coach_profile : subject.coach_profile) do
      subject.lock!
      raise Admin::Refused, "HiCoach has paid the coach for that #{what} already." if subject.unpaid_charge&.covered?

      payer = User.uncached { User.lock("FOR SHARE").find(subject.payer_id) }
      raise Admin::Refused, "#{payer.name}'s account is switched on, so HiCoach charges the card as usual." unless Identity::Access.refused?(payer)
      unless waiting(payer, now: now).any? { _1[:subject] == subject }
        raise Admin::Refused, "That #{what} isn't waiting to be charged any more."
      end

      # The charging job waits for it too: if the coach didn't show up, nobody is paid for it.
      if NoShows.waiting?(subject)
        raise Admin::Refused, "A report that the coach didn't show up is waiting for an answer on that #{what}. HiCoach can pay the coach once it is settled."
      end

      if place && subject.group_class.waiting_weather_report
        raise Admin::Refused, "A weather report is waiting for an answer on that class. HiCoach can pay the coach once it is settled."
      end

      charge = if place
        Payments::Unpaid.record_class(subject, nil, now: now, reason: REASON)
      else
        # As CardChargesJob#finish_lessons: credit bought since booking is used first.
        if subject.status == "confirmed"
          Credits::Settle.new(subject, now: now, at_the_end: true).call
          subject.update!(status: "completed")
        end
        Payments::Unpaid.record(subject, nil, now: now, reason: REASON)
      end
      # Nothing to owe: the card's money was taken meanwhile, or (a lesson) credit bought since pays for it all.
      unless charge
        raise Admin::Refused, "That #{what} is paid already." if subject.card_payments.exists?(status: "charged")
        raise Admin::Refused, "Credit pays for all of that lesson now, so there is nothing for HiCoach to pay."
      end

      Payments::Unpaid.cover(charge, by: by, now: now)
    end
    # What is owed is made and covered in one go here, which its own after_update_commit doesn't see.
    Payments::Unpaid.tell_coach_paid(charge)
    charge
  end
end
