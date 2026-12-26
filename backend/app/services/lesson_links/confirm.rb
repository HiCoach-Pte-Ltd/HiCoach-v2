module LessonLinks
  # The student confirms a lesson link on its page (spec, "Payment links", "New students" and "Lesson
  # links and Invite: answers of 7 Dec 2026"). While payments are on, a lesson with a part to pay by
  # card needs a saved card (card_needed), and one starting within 6 days has that part held on the
  # card first (Payments::PlaceHold): a declined card confirms nothing (card_declined). A later
  # lesson, and a series' later weeks, are held by CardHoldsJob. Someone with a lesson that is still
  # unpaid can't confirm until it is paid (payment_owed; spec, "A lesson that is still unpaid").
  #
  # - Only the account the link is for may confirm: the payer the coach picked, or for a new student
  #   whoever claims it first. Claiming fills in the learner: the student's own name, or for a link
  #   marked for a child the child's name, with the account as the parent who pays.
  # - A link that leaves the place to the student needs it now. While place search works they pick
  #   it on the page first (ChoosePlace), which sets its distance charge; a place only typed is
  #   refused (place_pick). While it doesn't, the place is typed here and has no charge.
  # - The lesson is confirmed and every other request waiting for its time is declined
  #   (Requests::DeclineCompeting); a series link becomes an active series, as when a coach accepts a
  #   series request (Requests::AcceptSeries, from_link).
  # - If the time has been taken meanwhile (a confirmed lesson, a series' held week, a holiday, or
  #   for a series link a weekly class at its time with no room before it), the
  #   link closes as taken instead, and the coach is told (link_taken), as when they accept another
  #   booking for it.
  # - The page and the app send back what they said the card pays (shown_cents). When that has changed since, because
  #   the student's credit was used or ran out, or another place was picked, nothing is held or confirmed
  #   (link_price_changed) and the page shows it as it is now.
  # - The student joins the coach's students; the coach is told (link_confirmed). Whoever accepted
  #   is emailed the lesson (Emails::LinkAccepted).
  class Confirm
    NAME_MAX = 80

    # ending: a Series::Ending::Summary for a series link whose series has an end date, else nil.
    Result = Data.define(:status, :skipped_dates, :ending)

    # birth_year: for a link marked for a child, the child's (Children.year); a new child needs it.
    # location_detail: the optional "Court or meeting point" line for a place the student chooses.
    # shown_cents: Page#shown_cents as the page was drawn; nil from an app build that doesn't send it, and then nothing
    # is compared. shown_place: the picked place's name as it was drawn, "" for none yet, compared the same way.
    # shown: Page#shown, the same. shown_card: the card it named (Page#paying_card).
    def initialize(link, user, now:, learner_name: nil, birth_year: nil, location_name: nil, location_detail: nil, shown_cents: nil,
                   shown_place: nil, shown: nil, shown_card: nil)
      @link = link
      @user = user
      @now = now
      @learner_name = learner_name.to_s.strip.presence
      @birth_year = Children.year(birth_year, now)
      @location_name = location_name.to_s.strip.presence
      @location_detail = location_detail.to_s.squish.presence
      @shown = shown_cents.to_s.strip.presence
      @shown_place = shown_place
      @shown_lesson = shown
      @shown_card = shown_card
      @coach = link.coach_profile
    end

    # Result status :confirmed or :taken. Raises Requests::Refused (link_closed, link_other_account,
    # payment_owed, card_needed, card_declined, card_needs_approval, card_hold_unavailable, link_name,
    # link_place_needed, place_pick, text_too_long, link_price_changed, not_parent).
    def call
      # Asked once, before the coach's lock: finding out can mean asking Google.
      @place_search = @link.place_chosen_by == "student" && Places.working?
      payment = hold_first
      confirm(payment)
    ensure
      # A hold placed for a confirmation that didn't go through is let go, also when someone else confirmed first.
      let_go(payment) if payment && !booked_for_me?
    end

    private

    def booked_for_me? = @link.first_lesson.reload.then { _1.status == "confirmed" && _1.payer_id == @user.id }

    # The hold a lesson starting within 6 days needs, placed before anything is confirmed and outside
    # the coach's lock (Airwallex can take seconds). Nil when none is due, or when the time has been
    # taken: confirming then closes the link.
    def hold_first
      lesson = @link.first_lesson
      due = Payments::PlaceHold.due?(lesson, @now, confirming: @user)
      return unless due || leftovers(lesson).exists?

      free = CoachLock.with(@coach) do
        @link.reload
        check(lesson.reload)
        free?(lesson)
      end
      return unless free

      # Not let_go: when one can't be let go, nothing is confirmed.
      leftovers(lesson).find_each do |payment|
        # Money taken from this login, for less than the lesson costs now: it pays its part, and the hold is for the rest.
        next Payments::TakenEarly.accept(payment, now: @now) if payment.taken_early_at && payment.payer_id == @user.id

        # Not once its owner has the lesson: they have it with their money held (still_held?).
        Payments::ReleaseHold.new(payment, now: @now, unless_booked: true).call
        next if payment.payer_id == @user.id

        # Only letting it go showed that their bank had taken it: it becomes their credit, unless they have the lesson.
        Payments::TakenEarly.let_go(payment, now: @now) if payment.held? && payment.taken_early_at
        MoneyBack.tell([ payment ])
      end
      # Money let go just now can be credit that pays for all of it.
      return unless Payments::PlaceHold.due?(lesson.reload, @now, confirming: @user)

      payment = Payments::PlaceHold.new(lesson, now: @now, payer: @user).call
      # No payment: the login isn't a customer at Airwallex yet, which adding a card makes it.
      refuse("card_needed") if payment.nil?
      # Someone else opened the link meanwhile: their try let this one go, or this is the payment their own card is asked
      # for, which never pays for this login's lesson. No bank said no.
      overtaken(lesson) if payment.payer_id != @user.id || payment.status == "released"
      return payment if payment.held?

      # A bank that wants the student's approval: this try is let go, and the student approves a
      # fresh payment on its own page (Payments::Approval), then confirms again.
      code = payment.status == "needs_action" ? "card_needs_approval" : "card_declined"
      let_go(payment)
      refuse(code)
    rescue Payments::Unavailable
      refuse("card_hold_unavailable")
    end

    # Says that the link has closed when they have the lesson by now; else it can still be had, so to try again.
    def overtaken(lesson)
      CoachLock.with(@coach) do
        @link.reload
        check(lesson.reload)
      end
      refuse("card_hold_unavailable")
    end

    # Holds from an earlier try that this confirmation must not use: another login's (a new student's link can be
    # opened by anyone, and that person's card would pay for this lesson), or for an amount the card no longer pays.
    # Not money taken early from this login that covers the lesson, whatever credit they have since: it pays for it.
    def leftovers(lesson)
      own = Payments::TakenEarly.paid_by(@user, lesson)
      open = lesson.card_payments.open
      return Payments::TakenEarly.too_little?(own, lesson, now: @now) ? open : open.where.not(id: own.id) if own&.held?

      open.where.not(payer: @user, amount_cents: Lessons::Payment.new(lesson, now: @now, confirming: @user).card_cents)
    end

    def let_go(payment)
      Payments::ReleaseHold.new(payment, now: @now).call
    rescue Payments::Unavailable
      # CardHoldsJob lets it go.
      nil
    end

    def check(lesson)
      refuse("link_closed") unless Page.open?(@link, lesson, @now)
      refuse("link_own") if @user.id == @coach.user_id
      refuse("link_other_account") unless Page.for_user?(@link, lesson, @user)
      refuse("coach_off") unless Identity::Access.bookable?(@coach)
      refuse("account_stopped") if BookingStop.stopped?(@user)
      refuse("payment_owed") if Payments.on? && UnpaidCharge.owing_by?(@user)
      page = Page.new(@link, @user, now: @now)
      refuse("card_needed") if page.card_missing?
      # A parent another parent removed since. A week of a weekly lesson they already have stays theirs (Series::WeekAsLink).
      Children.parent!(@user, lesson.learner) unless lesson.recurring_series_id && @link.recurring_series_id.nil?
      read_inputs(lesson)
      check_lesson(page.shown) if @shown_lesson
      refuse_other_price(page.shown_cents)
      Shown.check_card!(@shown_card, page.paying_card)
    end

    def check_lesson(shown)
      same_place = @shown_lesson.split("-").first == shown.split("-").first
      Shown.check!(@shown_lesson, shown, same_place ? Copy.other_weeks("lesson") : Copy.refusal("link_does_other"))
    end

    def refuse_other_price(cents)
      refuse("link_price_changed") if Payments.on? && @shown && @shown != cents.to_s
    end

    # Picked in another window since, at the same price or it is refused as another price.
    def refuse_other_place(lesson)
      return if !@shown_place.is_a?(String) || lesson.place_id.nil? || lesson.location_name == @shown_place

      raise Requests::Refused.new("link_place_changed", "#{Copy.changed_since('somebody')} The place now: #{lesson.location_name}.")
    end

    def confirm(payment)
      CoachLock.with(@coach) do
        @link.reload
        lesson = @link.first_lesson
        check(lesson)
        next taken(lesson) unless free?(lesson)
        agreed = Lessons::Payment.new(lesson, now: @now, confirming: @user).then { { surcharge_cents: _1.surcharge_cents, surcharge_km: _1.surcharge_km } if _1.agreed }
        # Someone else opened the link meanwhile and their try let this hold go.
        refuse("card_hold_unavailable") if payment && !still_held?(payment)

        claim(lesson)
        lesson.reload.update!(agreed) if agreed
        skipped, ending = @link.recurring_series ? confirm_series : [ confirm_lesson(lesson.reload), nil ]
        CoachStudent.find_or_create_by!(coach_profile: @coach, payer: @user, learner: lesson.reload.learner) do |pair|
          pair.joined_on = @now.in_time_zone.to_date
        end
        # The credit is taken as the lesson is confirmed: by then its last day can be over, or another lesson have it.
        # Money the card paid already (TakenEarly) pays for the lesson whatever credit it takes.
        refuse_other_price(Lessons::Payment.new(lesson, now: @now).card_cents) unless Payments::TakenEarly.waiting(lesson)
        tell_coach(lesson)
        Emails::LinkAccepted.send_for(@link, @user)
        Chat::Live.card(@link)
        Result.new(status: :confirmed, skipped_dates: skipped, ending: ending)
      end
    end

    # With the payment locked until the lesson is booked, so nobody lets it go in between. Somebody letting it go right now
    # keeps it locked while Airwallex answers: that isn't waited for, as everything else of this coach would wait too.
    def still_held?(payment)
      connection = ActiveRecord::Base.connection
      connection.execute("SET LOCAL lock_timeout = '1s'")
      held = payment.lock!.held?
      connection.execute("SET LOCAL lock_timeout TO DEFAULT")
      held
    rescue ActiveRecord::LockWaitTimeout
      refuse("card_hold_unavailable")
    end

    def new_student?(lesson) = lesson.payer_id.nil?

    def read_inputs(lesson)
      if new_student?(lesson) && @link.claimed_by_id.nil?
        refuse("link_name") if @learner_name.nil?
        refuse("text_too_long") if @learner_name.length > NAME_MAX
        raise Requests::Refused.new("child_birth_year", Copy.child_birth_year(@learner_name)) if @link.for_child && @birth_year.nil?
        Children.parent!(@user, same_child) if same_child
      end
      return unless @link.place_chosen_by == "student"

      refuse("text_too_long") if @location_detail && @location_detail.length > Places::Choice::DETAIL_MAX
      refuse_other_place(lesson)
      return if lesson.place_id # picked on the page, with its distance charge (ChoosePlace)

      refuse("place_pick") if @place_search
      refuse("link_place_needed") if @location_name.nil?
      refuse("text_too_long") if @location_name.length > Form::PLACE_MAX
    end

    # A series link is taken as well when a weekly class has come to have its time with no room
    # before it (one with room ends the series there: Requests::AcceptSeries).
    def free?(lesson)
      Requests::TimeCheck.refuse_unless_free!(@coach, lesson.starts_at, lesson.ends_at, except_lesson: lesson)
      series = @link.recurring_series
      return true unless series

      stop = Series::Clash.stop_for_class(@coach, Series::Occurrences.new(series), from: @now)
      stop.nil? || stop.ends_on.present?
    rescue Requests::Refused
      false
    end

    def taken(lesson)
      Close.call(lesson, kind: "another_booking_accepted", now: @now, told: @user)
      Notify.record(user: @coach.user, kind: "link_taken", lesson: lesson,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
                            learner_name: lesson.learner.name })
      Result.new(status: :taken, skipped_dates: [], ending: nil)
    end

    def claim(lesson)
      changes = {}
      if @link.place_chosen_by == "student"
        changes[:location_name] = @location_name if lesson.place_id.nil?
        changes[:location_detail] = @location_detail
      end
      if new_student?(lesson)
        changes[:payer] = @user
        changes[:learner] = claimed_learner(lesson.learner)
      end
      @link.waiting_records.each { _1.update!(changes) } if changes.any?
      @link.update!(claimed_by: @user, claimed_at: @now) unless @link.claimed_by_id
    end

    # The child of that name the account already has, when the link is for a child.
    def same_child = (Children.named(@user, @learner_name) if @link.for_child)

    # The "New student" learner becomes the child (with the account as parent) or the student; a
    # student who already learns under their own account, or a child the parent already has, keeps that learner.
    def claimed_learner(placeholder)
      return Children.find_or_add(@user, name: @learner_name, birth_year: @birth_year, now: @now) if same_child

      if @link.for_child
        placeholder.update!({ name: @learner_name, birth_year: @birth_year }.compact)
        GuardianLink.find_or_create_by!(parent: @user, learner: placeholder)
        return placeholder
      end

      own = Learner.find_by(user: @user)
      return own if own

      placeholder.update!(user: @user, name: @learner_name)
      placeholder
    end

    def confirm_lesson(lesson)
      lesson.update!(status: "confirmed")
      Requests::DeclineCompeting.call(@coach, starts_at: lesson.starts_at, ends_at: lesson.ends_at, except: lesson, now: @now)
      OtherParents.tell_of("booked", lesson, by: @user)
      []
    end

    # [the dates skipped, the series' ending or nil]
    def confirm_series
      result = Requests::AcceptSeries.new(@coach, @link.recurring_series, now: @now, from_link: true).call
      [ result.skipped_dates, result.ending ]
    end

    def tell_coach(lesson)
      Notify.record(user: @coach.user, kind: "link_confirmed", lesson: (lesson unless @link.recurring_series),
                    series: @link.recurring_series,
                    data: { starts_at: lesson.starts_at.in_time_zone.iso8601, learner_name: lesson.learner.name,
                            payer_name: @user.name })
    end

    def refuse(code)
      raise Requests::Refused.new(code, Copy.refusal(code))
    end
  end
end
