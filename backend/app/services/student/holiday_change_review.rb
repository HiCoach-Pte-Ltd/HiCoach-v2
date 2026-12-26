module Student
  # The page that asks before a holiday is removed or its dates are changed (spec, "Student
  # holidays and skipped weeks": removing or shortening, 9 Dec 2026): the weekly lessons and class
  # places that come back, what stays cancelled and why, and, for days the new dates add, what is
  # cancelled (StudentHolidays::Change). Every sentence is written here; the view shows it as given.
  class HolidayChangeReview
    Line = HolidayReview::Line
    # A place in a one-off class the holiday gave up, with the class's page to join again: its path
    # on hicoach.app, and its whole address for the app.
    Rejoin = Data.define(:line, :path, :url)

    WHY = {
      "one_off" => "only weekly lessons come back. You can book it again.",
      "new_day" => "the weekly lesson's new day that week is still in the holiday.",
      "soon" => "it's less than 24 hours away.",
      "charged" => "it was a late cancellation.",
      "ended" => "the weekly lesson has ended.",
      "full" => "the class is full.",
      "made_up" => "another time was picked for it.",
      "old_app" => "HiCoach gives back what was paid for it in the old app."
    }.freeze

    def initialize(change, user, now:)
      @change = change
      @user = user
      @now = now
      @learner = change.holiday.learner
    end

    # "Remove Chloe's holiday?", "Change your holiday?"
    def title
      "#{@change.removing? ? 'Remove' : 'Change'} #{own?(@learner) ? 'your' : "#{Family.first_name(@learner.name, @user)}'s"} holiday?"
    end

    # The dates it had when this was asked, sent back with the press (StudentHolidays::Change).
    def was = @change.was
    def shown = @change.shown

    # "Sat 19 Dec – Sat 9 Jan." or "From Sat 19 Dec – Sat 9 Jan to Sat 19 – Sat 26 Dec.", and for
    # a holiday that has started and is removed, that its past days stay.
    def intro_lines
      was = HolidaysPage.dates(*@change.was)
      return [ "From #{was} to #{HolidaysPage.dates(*@change.after)}." ] unless @change.removing?

      [ "#{was}.", ("It has started, so the days up to yesterday stay as holiday." if @change.started?) ].compact
    end

    # For dates longer than a month, in case they were a slip.
    def warning
      Coach::HolidayLines.long_warning(*@change.after) unless @change.removing?
    end

    # Everything the change does, earliest first: what comes back and what stays, then what the
    # days added cancel.
    def lines
      @lines ||= (back_lines + staying_lines + class_lines).sort_by(&:first).map(&:last) + added_reviews.flat_map(&:lines)
    end

    def nothing_line
      "Nothing changes for your lessons." if lines.empty? && rejoins.empty?
    end

    def rejoins
      @rejoins ||= @change.places_to_rejoin.map do |place|
        group_class = place.group_class
        Rejoin.new(line: "#{whose(place.learner)} place in #{group_class.shown_title} on #{Copy.day_time(group_class.starts_at)} " \
                         "stays given up.#{still_paid(place)} You can join the class again while there's a place.",
                   path: URI(group_class.url).path, url: group_class.url)
      end
    end

    # The link beside each rejoin line.
    def rejoin_label = "Open the class"

    # "Chloe's weekly lesson with Daniel starts again on Sat 16 Jan.", when the holiday now ends later.
    def resume_lines
      added_reviews.select { _1.ends_on == ends_on }.flat_map(&:resume_lines)
    end

    # "Daniel is told." Nil when nothing changes with a coach.
    def told_line
      coaches = @change.coaches.map { coach_first_name(_1) }.uniq
      "#{coaches.to_sentence} #{coaches.one? ? 'is' : 'are'} told." if coaches.any?
    end

    def button = @change.removing? ? "Remove holiday" : "Change dates"
    def keep_label = "Keep the holiday as it is"

    # What the button sends back for a change of dates; nil when removing.
    def starts_on = (@change.after&.first&.iso8601 unless @change.removing?)
    def ends_on = (@change.after&.last&.iso8601 unless @change.removing?)

    private

    def own?(learner) = learner.user_id == @user.id
    def whose(learner) = own?(learner) ? "Your" : "#{Family.first_name(learner.name, @user)}'s"
    def coach_first_name(coach) = Copy.first_name(coach.user.name)

    def added_reviews
      @added_reviews ||= @change.added_plans.map { HolidayReview.new(_1, @user, now: @now) }
    end

    # "Sat 19 Dec, 11:00 am with Daniel, for Chloe"
    def title_for(starts_at, coach, learner)
      "#{Copy.day_time(starts_at)} with #{coach_first_name(coach)}#{", for #{learner.name}" unless own?(learner)}"
    end

    def why_text(why) = WHY[why]

    def back_lines
      @change.back.map do |item|
        [ item.starts_at, Line.new(title: title_for(item.starts_at, item.series.coach_profile, item.series.learner),
                                   detail: "Back on.", charged: false) ]
      end
    end

    # A week with no lesson made says so only when there is something to tell: the coach's time
    # has gone, or another holiday covers it.
    def staying_lines
      @change.staying.filter_map do |item|
        next if item.lesson.nil? && !%w[taken coach_away away made_up].include?(item.why)

        start = item.lesson ? "Stays cancelled" : "No lesson that week"
        [ item.starts_at, Line.new(title: title_for(item.starts_at, item.coach, item.learner),
                                   detail: "#{start}: #{why_text(item.why) || why_line(item.why, item.coach, item.learner)}", charged: false) ]
      end
    end

    def class_lines
      (@change.class_back + @change.class_staying).map do |item|
        group_class = item.group_class
        detail = if item.why
          "#{whose(item.member.learner)} place stays given up: #{why_text(item.why) || why_line(item.why, group_class.coach_profile, item.member.learner)}#{still_paid(item.place)}"
        else
          "#{whose(item.member.learner)} place is back."
        end
        [ group_class.starts_at, Line.new(title: "#{group_class.shown_title}, #{Copy.day_time(group_class.starts_at)}", detail: detail, charged: false) ]
      end
    end

    # " Lisa still pays S$60 for it.", for a class place given up too late to cancel free, or nil.
    def still_paid(place)
      return unless place&.late?

      " #{place.payer_id == @user.id ? 'You still pay' : "#{Copy.first_name(place.payer.name).upcase_first} still pays"} #{Copy.money(place.late_charge_cents)} for it."
    end

    def why_line(why, coach, learner)
      case why
      when "taken" then "#{coach_first_name(coach)} has given this time to someone else."
      when "coach_away" then "#{coach_first_name(coach)} is away then."
      when "away" then "#{own?(learner) ? 'you are' : "#{Family.first_name(learner.name, @user)} is"} away for another holiday."
      end
    end
  end
end
