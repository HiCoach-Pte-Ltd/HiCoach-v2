module Admin
  # Staff change one upcoming lesson (spec, "Admin panel sign-in", students piece, decided by Joshua
  # on 9 Dec 2026): its day and time, its length and its place, with a typed reason, after both sides
  # agreed. Only a confirmed lesson that hasn't started.
  #
  # - This lesson: it moves and takes its new length (a week of a weekly lesson is recorded as
  #   moved, as when a reschedule is accepted).
  # - This and later lessons (a lesson of a running weekly lesson): a new time is carried out as an
  #   accepted "this and all later" reschedule (Reschedules::ApplySeriesChange: weeks the new time
  #   can't have are skipped and the student told); a new length is given to every week from this
  #   one, made or not, refused if a week already made would then clash; a new place goes to them all
  #   (Lessons::EditDetails).
  # - A new time or length is checked as accepting a reschedule is (Requests::TimeCheck), and the
  #   place's distance charge is worked out again. The price is the lesson's rate for its new length;
  #   credit follows the lesson (Lesson#settle_credit) and the hold is redone by CardHoldsJob.
  # - A new time or length closes the requests to move the lesson that still wait for an answer (closing):
  #   accepted later, one would undo what staff set, the price included. A new place closes none.
  # - A new time by when the card had to be there already, with nothing held and nobody who can still pay in time: the lesson
  #   would be cancelled minutes later. Staff read that first, and nothing changes until they press again (check_paid_in_time!).
  # - Kept as a LessonChange. The coach and whoever pays are told (lesson_changed_by_hicoach), and the parent
  #   who had asked to move it; the reason stays with staff.
  class ChangeLesson
    SCOPES = %w[this_lesson all_later].freeze
    LENGTHS = LessonLinks::Form::LENGTHS
    REASON_MAX = 500
    # What the notice says about the lesson before and after.
    TOLD = %w[starts_at ends_at location_name location_detail].freeze

    # starts_at: the new start or nil; minutes: the new length or nil; place_ticket and place_session:
    # a place picked from the suggestions (Places::Ticket), or nil to keep the place. known: what staff read before they
    # pressed again (TooLate#known).
    def self.call(lesson, **options) = new(lesson, **options).call

    # The waiting requests to move the lesson that a new time or length closes. For this and later lessons: every one
    # for a lesson from this one on, and one for an earlier lesson that would change these with it.
    def self.closing(lesson, scope:)
      waiting = RescheduleRequest.where(status: "waiting").order(:created_at, :id)
      usual = lesson.series_usual_starts_at
      return waiting.where(lesson: lesson) unless scope == "all_later" && usual

      waiting.joins(:lesson).where(lessons: { recurring_series_id: lesson.recurring_series_id })
             .where("lessons.series_usual_starts_at >= :usual OR reschedule_requests.scope = 'all_later' OR reschedule_requests.until_on >= :date",
                    usual: usual, date: usual.in_time_zone.to_date)
    end

    # What making the lesson longer can do to it (CardHoldsJob: the hold that is too small is let go, and a new one is
    # tried), said on the form before staff save. Nil when no card pays for a longer one or none can say no: payments
    # off, credit or a code pays for all of it, the longest length, money already taken (check_not_paid!),
    # or a lesson from the old app that goes ahead whatever the card says. With no saved card: no_card_line.
    def self.longer_line(lesson, now:)
      return unless Payments.on? && lesson.duration_minutes < LENGTHS.last
      return no_card_line(lesson, now: now) unless Payments::PlaceHold.card_for(lesson.payer)
      return unless Lessons::Payment.new(lesson, now: now).card_cents.positive?

      held = lesson.card_payments.find_by(status: "held")
      return if held&.taken_early_at || Payments::CardGrace.paid_at_once?(lesson)

      card = "#{lesson.payer.name}'s card"
      # A hold lost after the deadline doesn't cancel the lesson (LostHold).
      coach_asked = held ? now >= Payments::PlaceHold.deadline(lesson) : LostHold.payment_for(lesson)
      no = coach_asked ? "#{lesson.coach_profile.user.name} is asked whether to teach it anyway" : "the lesson is cancelled"
      return "A longer lesson needs a bigger hold on #{card}. If the card says no, #{no}." unless held

      "#{Copy.money(held.amount_cents)} is held on #{card} now. A longer lesson that costs more needs a bigger hold. If the card says no, #{no}."
    end

    # For a lesson that needs no card as it is, because credit or a code pays for all of it: what a card would have to pay
    # for each longer length, and what CardHoldsJob then does (Payments::MadeLonger): with no card it is cancelled at the
    # hold's deadline, or taught and owed when that has passed. Nil when every length is paid for too, and for a
    # coach-confirmed week before then, which goes out as a link.
    def self.no_card_line(lesson, now:)
      payer = lesson.payer
      return if payer.nil? || lesson.card_payments.any? || Lessons::Payment.new(lesson, now: now).card_cents.positive?

      deadline = Payments::PlaceHold.deadline(lesson)
      return if (now < deadline && Series::WeekAsLink.for?(lesson)) || Payments::CardGrace.paid_at_once?(lesson)

      longer = Lesson.find(lesson.id) # changed here only, never saved
      parts = LENGTHS.select { _1 > lesson.duration_minutes }.filter_map do |minutes|
        longer.ends_at = longer.starts_at + minutes.minutes
        cents = Lessons::Payment.new(longer, now: now, credit: Credits::Settle.would_hold(longer, now: now)).card_cents
        "#{Copy.money(cents)} for #{Copy.duration(minutes)}" if cents.positive?
      end
      return if parts.empty?

      after = now < deadline ? "They are asked to add one, and without it the lesson is cancelled on #{Copy.day_time(deadline)}. A new day or time changes when." :
                               "The lesson goes ahead, and what isn't paid when it ends is owed. A new day or time can change that."
      "#{payer.name} has no card, so the card's part of a longer lesson can't be held: #{parts.to_sentence(last_word_connector: " and ")}. #{after}"
    end

    # The lesson's day, start and minutes as the form shows them: "2026-12-19 11:00 60". It goes along with the form (seen:),
    # so a page from before somebody moved the lesson can't put the old time or length back.
    def self.shown(lesson) = "#{lesson.starts_at.in_time_zone.strftime('%Y-%m-%d %H:%M')} #{lesson.duration_minutes}"

    # The refusal that asks first. known goes along with the next press: it counts for that time and that reason alone.
    class TooLate < Refused
      attr_reader :known

      def initialize(message, known:)
        super(message)
        @known = known
      end
    end

    def initialize(lesson, by:, now:, reason:, scope: "this_lesson", starts_at: nil, minutes: nil, place_ticket: nil,
                   place_session: nil, location_detail: nil, seen: nil, known: nil)
      @lesson = lesson
      @by = by
      @now = now
      @reason = reason.to_s.strip
      @scope = scope.to_s.presence || "this_lesson"
      @starts_at = starts_at
      @minutes = minutes
      @ticket = place_ticket.to_s.presence
      @session = place_session
      @detail = location_detail
      @seen = seen
      @known = known
    end

    # The LessonChange.
    def call
      raise Refused.new("Write why the lesson is changed.", field: :reason) if @reason.empty?
      raise Refused.new("Keep the reason under #{REASON_MAX} characters.", field: :reason) if @reason.length > REASON_MAX
      raise Refused.new("Pick a length from the list.", field: :minutes) if @minutes && !LENGTHS.include?(@minutes)
      raise Refused.new("Pick this lesson, or this and later lessons.", field: :scope) unless SCOPES.include?(@scope)

      # Before the coach's lock: picking the place can mean asking Google.
      pick = Places::Chosen.read(coach, @ticket, by: nil, now: @now, session: @session, tiers: @lesson.surcharge_tiers) if @ticket

      change = CoachLock.with(coach) do
        @lesson.reload
        check_lesson!
        check_seen!
        was = snapshot(@lesson)
        new_start = @starts_at || @lesson.starts_at
        new_minutes = @minutes || @lesson.duration_minutes
        moves = new_start != @lesson.starts_at
        lengthens = new_minutes != @lesson.duration_minutes
        raise Refused.new("Change the day, time, length or place.", field: :date) unless moves || lengthens || pick
        raise Refused.new("Pick a time that hasn't passed.", field: :date) if moves && new_start <= @now
        check_not_paid! if lengthens

        @skipped = []
        @lessons = 1
        @closed = moves || lengthens ? close_requests! : []
        if all_later? then change_later!(new_start, new_minutes, moves, lengthens)
        elsif moves || lengthens then change_this!(new_start, new_minutes)
        end
        place!(pick) if pick
        @lesson.reload
        record = LessonChange.create!(lesson: @lesson, staff: @by, scope: @scope, reason: @reason, was: was, became: snapshot(@lesson),
                                      created_at: @now)
        check_paid_in_time! if moves
        tell(record)
        record
      end
      change
    end

    private

    def coach = @lesson.coach_profile
    def series = @series ||= (@lesson.recurring_series if @lesson.recurring_series&.status == "active")
    def all_later? = @scope == "all_later"

    def check_lesson!
      unless @lesson.status == "confirmed" && @lesson.starts_at > @now
        raise Refused, "Only a booked lesson that hasn't started can be changed."
      end
      return unless all_later? && (series.nil? || @lesson.series_usual_starts_at.nil?)

      raise Refused, "This lesson isn't part of a running weekly lesson, so only it can be changed."
    end

    def check_seen!
      return if @seen.nil? || @seen == self.class.shown(@lesson)

      raise Refused, "This lesson was changed while the page was open. It is now on #{Copy.day_time(@lesson.starts_at)}, " \
                     "#{Copy.duration(@lesson.duration_minutes)} long. Your change wasn't made: check the page, then send it again."
    end

    # Money taken early pays for the lesson as it was booked, and nothing more is taken for it or given back
    # (Payments::TakenEarly): for another length the lesson is cancelled, which gives it back as credit.
    def check_not_paid!
      ids = all_later? ? later_lessons.map(&:id) : [ @lesson.id ]
      paid = CardPayment.where(lesson_id: ids, status: "held").where.not(taken_early_at: nil).first or return

      raise Refused, "#{Copy.money(paid.charged_cents)} was already taken from the card for the lesson on " \
                     "#{Copy.day_time(paid.lesson.starts_at)}, so its length can't change. If the coach or the student cancels it, " \
                     "the money comes back as credit with the coach, and the new length can be booked."
    end

    # Looked at once the lesson is changed, as CardHoldsJob will: its credit and its price can be others now.
    # Refusing undoes the change. Only this lesson: a later week is days away.
    def check_paid_in_time!
      why = Payments::TooLateToHold.why(@lesson, now: @now) or return
      known = "#{why} #{@lesson.starts_at.in_time_zone.iso8601}"
      return if known == @known

      payer = @lesson.payer.name
      pays = Copy.money(Lessons::Payment.new(@lesson, now: @now).card_cents)
      problem, first = {
        no_card: [ "#{payer} has no card that works, and #{pays} of this lesson is paid by card.", "add a card" ],
        approval: [ "#{payer} still has to approve the #{pays} for this lesson with their bank.", "approve it" ],
        declined: [ "#{payer}'s card was declined for the #{pays} this lesson costs it.", "add another card" ]
      }.fetch(why)
      raise TooLate.new("Nothing is changed yet. #{problem} For this new time that had to be put right by " \
                        "#{Copy.day_time(Payments::PlaceHold.deadline(@lesson))}, so HiCoach cancels the lesson " \
                        "at its next check of the cards, normally within 5 minutes. Ask #{Copy.first_name(payer)} to #{first} first, or pick a later time. To change it anyway, press 'Change the lesson' again.", known: known)
    end

    # A weekly lesson's weeks move by less than a week, so none lands on another's (SeriesPeriod).
    def check_within_a_week!(new_start)
      return if Coach::SeriesChangeOptions.offset_minutes(@lesson, new_start)

      raise Refused.new('This and later lessons can move by less than a week. To move only this one, pick "This lesson only".', field: :date)
    end

    # Before the change, which would else decline a request for the very time staff pick as taken by someone else.
    def close_requests!
      self.class.closing(@lesson, scope: @scope).includes(:requested_by, lesson: [ :payer, :learner, :coach_profile ]).to_a
          .each { _1.update!(status: "withdrawn", updated_at: @now) }
    end

    def change_this!(new_start, new_minutes)
      new_end = new_start + new_minutes.minutes
      free!(new_start, new_end, except_lesson: @lesson)
      @lesson.move_to!(new_start, new_end, by: @by)
      record_moved_week if @lesson.recurring_series && @lesson.series_usual_starts_at
      ::Requests::DeclineCompeting.call(coach, starts_at: new_start, ends_at: new_end, except: [ @lesson ], now: @now)
    end

    # Every week from this one: the new time as an accepted "this and all later" reschedule, then the
    # new length.
    def change_later!(new_start, new_minutes, moves, lengthens)
      if moves
        check_within_a_week!(new_start)
        length = @lesson.duration_minutes.minutes
        free!(new_start, new_start + length, except_lesson: @lesson, except_series: series)
        request = RescheduleRequest.create!(lesson: @lesson, requested_by: @by, new_starts_at: new_start,
                                            new_ends_at: new_start + length, scope: "all_later")
        result = Reschedules::ApplySeriesChange.call(request, by: @by, now: @now)
        request.update!(status: "accepted", answered_at: @now, answered_by: @by)
        @skipped = result.skipped_dates
      end
      later = later_lessons
      @lessons = later.size
      lengthen!(later, new_minutes) if lengthens
    end

    def later_lessons
      series.lessons.where(status: Lesson::OPEN_STATUSES).where("series_usual_starts_at >= ?", @lesson.series_usual_starts_at)
            .where("ends_at > ?", @now).order(:starts_at).to_a
    end

    def lengthen!(lessons, minutes)
      lessons.each do |lesson|
        ends_at = lesson.starts_at + minutes.minutes
        free!(lesson.starts_at, ends_at, except_lesson: lesson, except_series: series, on: lesson.starts_at)
        lesson.update!(ends_at: ends_at)
        ::Requests::DeclineCompeting.close_classes(coach, starts_at: lesson.starts_at, ends_at: ends_at, now: @now)
        SeriesWeek.where(lesson: lesson, status: "moved").update_all(ends_at: ends_at, updated_at: @now)
      end
      series.update!(duration_minutes: minutes)
    end

    def place!(pick)
      params = { location_name: pick.name, place_id: pick.place.id, location_detail: @detail, scope: @scope }
      edit = Lessons::EditDetails.new(coach, @lesson, ActionController::Parameters.new(params), now: @now, by_hicoach: true)
      edit.call
      @new_charge = edit.new_charge
    rescue ::Requests::Refused => e
      raise Refused, e.message
    end

    def record_moved_week
      week = SeriesWeek.find_or_initialize_by(recurring_series: @lesson.recurring_series, usual_starts_at: @lesson.series_usual_starts_at)
      week.update!(status: "moved", reason: "coach_choice", starts_at: @lesson.starts_at, ends_at: @lesson.ends_at, lesson: @lesson)
    end

    # Refuses, in words for staff, a time the coach can't take. on: the day named for a later week.
    def free!(starts_at, ends_at, on: nil, **except)
      ::Requests::TimeCheck.refuse_unless_free!(coach, starts_at, ends_at, **except)
    rescue ::Requests::Refused => e
      name = coach.user.name
      why = { "time_taken" => "#{name} has another lesson or class then", "on_holiday" => "#{name} is on holiday then",
              "held_by_series" => "that time is kept for another of #{name}'s weekly lessons" }.fetch(e.code, e.message)
      raise Refused, on ? "Not changed: on #{long(on)}, #{why}." : "Not changed: #{why}."
    end

    def snapshot(lesson)
      { starts_at: lesson.starts_at.in_time_zone.iso8601, ends_at: lesson.ends_at.in_time_zone.iso8601,
        location_name: lesson.location_name, location_detail: lesson.location_detail, surcharge_cents: lesson.surcharge_cents,
        card_cents: Lessons::Payment.new(lesson, now: @now).card_cents }
    end

    def tell(record)
      data = { scope: @scope, lessons: @lessons, skipped_dates: @skipped.map(&:iso8601), closed_requests: @closed.size,
               **record.became.slice(*TOLD).symbolize_keys, **record.was.slice(*TOLD).to_h { |key, value| [ :"was_#{key}", value ] },
               **@new_charge.to_h }
      [ coach.user, @lesson.payer, *OtherParents.of(@lesson), *@closed.flat_map { Reschedules::Answer.told(_1) } ].compact.uniq.each do |user|
        Notify.record(user: user, kind: "lesson_changed_by_hicoach", lesson: @lesson, series: (series if all_later?), data: data)
      end
    end

    def long(time) = time.in_time_zone.strftime("%a %-d %b")
  end
end
