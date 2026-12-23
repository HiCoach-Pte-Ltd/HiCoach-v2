module Coach
  # A change the coach sends again because its answer was lost (a court with poor signal). The first one did it, so its
  # service refuses the second, in words that read as if somebody else had been there ("That request isn't waiting for an
  # answer any more."). Each method here says whether what is asked is what the coach has done already; the controller
  # then answers as it did the first time (CoachController#once). Nothing is changed, told, counted or charged here.
  # Something else asked the second time (declining what was accepted, another reason) keeps its refusal.
  class SentAgain
    def initialize(coach_profile)
      @coach = coach_profile
      @user = coach_profile.user
    end

    # A booking accepted, at the time picked when it offered several, or declined.
    def booking?(lesson, accept:, starts_at: nil)
      lesson.reload
      return lesson.status == "declined" unless accept

      %w[confirmed class_made].include?(lesson.status) && (starts_at.nil? || lesson.starts_at == starts_at)
    end

    def series?(series, accept:)
      (accept ? %w[active class_made] : %w[declined]).include?(series.reload.status)
    end

    # What accepting a weekly request said the first time (Requests::AcceptSeries::Result): the weeks skipped because
    # their time was taken, and where it ends. The names of those who were told the time is taken aren't kept.
    def series_accepted(series, now:)
      skipped = if (made = series.group_class_series)
        planned = (made.starts_on..made.weeks_created_until).select { made.runs_on?(_1) }
        (planned - made.group_classes.map { _1.starts_at.in_time_zone.to_date }).map(&:iso8601)
      else
        series.series_weeks.where(status: "skipped", reason: "taken").where("usual_starts_at > ?", now).order(:usual_starts_at).map { usual_date(_1) }
      end
      ::Requests::AcceptSeries::Result.new(series: series, lessons: [], skipped_dates: skipped, declined_names: [],
                                           ending: (Series::Ending.summary(series, from: now) unless made))
    end

    # A student's request to move a lesson, answered this way by the coach.
    def reschedule_answer?(request, accept:, starts_at: nil)
      request.reload
      answered?(request, accept) && (!accept || starts_at.nil? || request.new_starts_at == starts_at)
    end

    # The coach's own request to move a lesson or its weekly lessons, still waiting for the student. weeks: as
    # Reschedules::Propose takes them; a week it only skips may have been left out.
    def proposal?(lesson, times:, scope:, until_on:, weeks:)
      request = lesson.reschedule_requests.where(status: "waiting", requested_by: @user).order(:created_at).last
      return false unless request && Array(weeks).all?(Hash)

      moved = request.reschedule_request_weeks.where(choice: "move").to_h { [ usual_date(_1), _1.new_starts_at ] }
      asked = Array(weeks).select { _1[:choice] == "move" }.to_h { [ _1[:date], (Time.zone.iso8601(_1[:starts_at].to_s) rescue nil) ] }
      request.scope == (scope.presence || "this_lesson") && request.until_on == (until_on if scope == "until") &&
        request.times.map(&:starts_at) == times.compact.sort && moved == asked
    end

    CANCELLED_AS = { "weather" => "weather", "student_asked" => "student", "other" => "coach", nil => "coach" }.freeze

    # A lesson cancelled for this reason; with all_later its weekly lesson has ended too.
    def cancellation?(lesson, reason:, scope:, detail:, note:)
      done = lesson.reload.cancellation
      done.present? && done.cancelled_by_id == @user.id && done.reason == CANCELLED_AS[reason.presence] &&
        same_words?(done.reason, done.detail, done.note, detail, note) && (scope != "all_later" || lesson.recurring_series&.status == "cancelled")
    end

    # Weeks of a weekly lesson the coach skipped: the first answer (SeriesWeekSkip#call), or nil.
    def skipped_weeks(series, dates)
      dates = Array(dates).map(&:to_s).uniq
      weeks = series.series_weeks.where(status: "skipped", reason: "coach").includes(:lesson).order(:usual_starts_at)
                    .select { dates.include?(usual_date(_1)) }
      return if weeks.empty? || weeks.size < dates.size

      occurrences = Series::Occurrences.new(series)
      { date: usual_date(weeks.first), dates: weeks.map { usual_date(_1) },
        line: SeriesWeekSkipLines.skipped(learner_name: series.learner.name, payer_name: series.payer.name,
                                          starts_at: weeks.map { _1.lesson&.starts_at || occurrences.for_usual(_1.usual_starts_at).starts_at },
                                          points: PenaltyPoint.where(lesson: weeks.filter_map(&:lesson)).count) }
    end

    # Weather stopped a lesson at this time.
    def weather_report?(lesson, stopped_at:)
      report = lesson.reload.weather_report
      report.present? && report.reported_by_id == @user.id && report.stopped_at == stopped_at
    end

    # A student's report about the weather, or that the coach didn't show up (lesson or place in a class).
    def weather_answer?(lesson, agree:) = answered?(StudentWeatherReport.find_by(lesson: lesson), agree)
    def no_show_answer?(subject, agree:) = answered?(NoShowReport.about(subject).first, agree)

    # "Teach it" or "Call it off".
    def lost_hold?(lesson, teach:)
      choice = LostHold.find_by(lesson: lesson)
      choice.present? && choice.answered_by_id == @user.id && choice.status == (teach ? "teaching" : "called_off")
    end

    # The words, and the files with them, this coach has sent about a lesson.
    def disagreement?(lesson, text:, file_ids:)
      sent = lesson.reload.disagreement
      return false unless sent&.written_by?("coach")

      (sent.side == "coach" ? sent.reason : sent.reply) == text.to_s.strip && (file_ids.blank? || files_added?(lesson, file_ids))
    end

    def files_added?(lesson, file_ids)
      ids = Array(file_ids).map(&:to_s).compact_blank.uniq
      lesson.disagreement.present? && ids.any? && lesson.disagreement.files.where(uploaded_by: @user, id: ids).count == ids.size
    end

    # A group class cancelled: what the first call returned (GroupClasses::Cancel::Result), or nil.
    def class_cancelled(group_class, scope:, reason:, detail:, note:)
      every_week = scope.to_s == "all_later"
      group_class.reload
      return unless group_class.status == "cancelled" && group_class.cancelled_reason == (reason == "weather" ? "weather" : "coach") &&
                    same_words?(group_class.cancelled_reason, group_class.cancelled_detail, group_class.cancelled_note, detail, note)

      classes = [ group_class ]
      if every_week
        weekly = group_class.group_class_series
        return unless weekly && (weekly.status == "cancelled" || weekly.ends_on&.before?(group_class.starts_at.in_time_zone.to_date))

        classes = weekly.group_classes.where(cancelled_at: group_class.cancelled_at).to_a
      end
      told = Notification.where(kind: "class_cancelled").where("data->>'group_class_id' IN (?)", classes.map(&:id)).order(:created_at).includes(:user)
      GroupClasses::Cancel::Result.new(group_class: group_class, told_names: told.map { _1.user.name }.uniq, every_week: every_week,
                                       points: PenaltyPoint.where(group_class: classes).count)
    end

    # Whether a student who cancelled a class late still counts.
    def late_cancel?(group_class, place_id, counts:) = group_class.places.find_by(id: place_id)&.still_counts == counts

    def class_weather?(group_class, stopped_at:) = !stopped_at.nil? && group_class.reload.weather_stopped_at == stopped_at

    # A holiday set for these days: the first answer (Holidays::Set#call), with nothing more to cancel or tell. Or nil,
    # also when something was booked in it since, which this wouldn't cancel.
    def holiday(starts_on:, ends_on:, now:)
      set = CoachHoliday.find_by(coach_profile: @coach, starts_on: starts_on, ends_on: ends_on) || return
      preview = HolidayPreview.new(@coach, starts_on: starts_on, ends_on: ends_on, now: now, except: set)
      answer = preview.call
      answer.merge(done: preview.done) if preview.items.empty? && preview.classes.empty?
    end

    # The same for a student: the holiday and its plan, or nil. Late charges waived the first time and
    # not asked for now, or the other way round, make it another request.
    def student_holiday(learner, starts_on:, ends_on:, waive:, now:)
      set = StudentHoliday.find_by(coach_profile: @coach, learner: learner, starts_on: starts_on, ends_on: ends_on) || return
      return unless set.cancellations.select(&:charged?).all? { _1.waived_at.present? == waive }

      plan = StudentHolidays::Plan.new(@user, learners: [ learner ], starts_on: starts_on, ends_on: ends_on, now: now, except: set, coach: @coach)
      [ set, plan ] if plan.items.empty? && plan.places.empty?
    end

    private

    def answered?(asked, yes)
      asked.present? && asked.answered_by_id == @user.id && asked.status == (yes ? "accepted" : "declined")
    end

    # The why and the note kept with a cancel are those sent; one for weather keeps neither.
    def same_words?(reason, detail, note, sent_detail, sent_note)
      reason == "weather" || (detail == sent_detail.presence && note == sent_note.to_s.squish.presence)
    end

    def usual_date(week) = week.usual_starts_at.in_time_zone.to_date.iso8601
  end
end
