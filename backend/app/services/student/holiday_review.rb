module Student
  # The page that asks before a holiday is set, hicoach.app/account/holidays/review (spec, "Student
  # holidays", 9 Dec 2026): everything the holiday would change (StudentHolidays::Plan), with what
  # each cancelled lesson costs, in the wording of the cancel page. Every sentence is written here;
  # the view shows it as given.
  class HolidayReview
    # charged: a late cancellation, shown in the warning colour.
    Line = Data.define(:title, :detail, :charged)

    def initialize(plan, user, now:)
      @plan = plan
      @user = user
      @now = now
    end

    # "Holiday, Sat 19 Dec – Sat 2 Jan"
    def title = "Holiday, #{HolidaysPage.dates(@plan.starts_on, @plan.ends_on)}"

    # "Away: you and Chloe."
    def away_line
      names = @plan.learners.map { own?(_1) ? "you" : _1.name }
      "Away: #{names.to_sentence}."
    end

    # For a holiday longer than a month, in case the dates were a slip.
    def warning = Coach::HolidayLines.long_warning(@plan.starts_on, @plan.ends_on)

    # Everything the holiday changes, earliest first.
    def lines
      @lines ||= (lesson_lines + booking_lines + place_lines).sort_by(&:first).map(&:last)
    end

    def nothing_line
      "Nothing is booked in those dates. No weekly lessons will be made in them." if @plan.empty?
    end

    # "Chloe's weekly lesson with Daniel starts again on Sat 9 Jan."
    def resume_lines = resumes("lesson", @plan.resumes) + resumes("class", @plan.class_resumes)

    # "Daniel is told." Nil when the holiday changes nothing.
    def told_line
      coaches = @plan.coaches.map { coach_first_name(_1) }.uniq
      "#{coaches.to_sentence} #{coaches.one? ? 'is' : 'are'} told." if coaches.any?
    end

    def button = "Set holiday"
    def back_label = "Go back"

    # What the button sends: the dates and who is away.
    def starts_on = @plan.starts_on.iso8601
    def ends_on = @plan.ends_on.iso8601
    def learner_ids = @plan.learners.map(&:id)
    def shown = @plan.shown

    private

    def own?(learner) = learner.user_id == @user.id
    def coach_first_name(coach) = Copy.first_name(coach.user.name)

    # " with Daniel"
    def with_coach(coach) = " with #{coach_first_name(coach)}"

    # "Sat 19 Dec, 11:00 am with Daniel, for Chloe"
    def title_for(starts_at, coach, learner)
      "#{Copy.day_time(starts_at)}#{with_coach(coach)}#{", for #{learner.name}" unless own?(learner)}"
    end

    def resumes(what, list)
      list.map do |resume|
        whose = own?(resume.learner) ? "Your" : "#{Family.first_name(resume.learner.name, @user)}'s"
        "#{whose} weekly #{what}#{with_coach(resume.coach)} starts again on #{Copy.day(resume.date)}."
      end
    end

    # [time, line] pairs, so everything sorts together.
    def lesson_lines
      @plan.items.map do |item|
        title = title_for(item.starts_at, item.coach, item.learner)
        next [ item.starts_at, Line.new(title: title, detail: "No lesson that week.", charged: false) ] unless item.lesson

        [ item.starts_at, Line.new(title: title, detail: "Cancelled. #{cost(item)}", charged: item.decision.charged) ]
      end
    end

    # What the cancelled lesson costs, in the cancel page's wording.
    def cost(item)
      line = CancelPage.new(item.lesson, scope: "this_lesson", now: @now, user: @user).intro_lines.first
      item.lesson.paid_in_old_app && !item.decision.charged ? "#{line} #{Copy::OLD_APP_STAYS_CANCELLED}" : line
    end

    def booking_lines
      @plan.bookings.map do |lesson|
        money = Payments::TakenEarly.back_clause(lesson, now: @now, for_payer: lesson.payer_id == @user.id)&.upcase_first || "Nothing is charged"
        [ lesson.starts_at, Line.new(title: title_for(lesson.starts_at, lesson.coach_profile, lesson.learner),
                                     detail: "The request is taken back. #{money}.", charged: false) ]
      end
    end

    def place_lines
      @plan.places.map do |place|
        group_class = place.group_class
        whose = own?(place.learner) ? "Your" : "#{Family.first_name(place.learner.name, @user)}'s"
        cents = GroupClasses::LateCancel.cost_cents(place, now: @now)
        given_up = place.starter? ? "#{whose == 'Your' ? 'You' : Family.first_name(place.learner.name, @user)} started this class, so it is cancelled for everyone." : "#{whose} place is given up."
        cost = if cents then GroupClasses::LateCancel.cost_line(place, cents, @user)
        elsif place.monthly then "It isn't refunded, because the month is paid for."
        else "Nothing is charged."
        end
        detail = "#{given_up} #{cost}"
        [ group_class.starts_at, Line.new(title: "#{group_class.shown_title}, #{Copy.day_time(group_class.starts_at)}",
                                          detail: detail, charged: !cents.nil?) ]
      end
    end
  end
end
