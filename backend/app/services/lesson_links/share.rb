module LessonLinks
  # How the coach shares a link (design Link-share): its address, a heading and the ready-made
  # message, for WhatsApp or anywhere else.
  #   heading  "Chloe's serve with Daniel Reyes" (the title, else "Tennis lesson with Daniel Reyes")
  #   message  "Hi Lisa, here's Chloe's next lesson with me: Wed 16 Dec, 8:00 am at Condo court, East
  #            Coast. Check the details and confirm here: hicoach.app/l/K7QM4-XP2RD"
  #            ("here's your lesson with me" to somebody the coach has no earlier lesson with here)
  #            (a series: "Hi Lisa, here's Chloe's weekly lesson with me: Wednesdays at 8:00 am from
  #            Wed 16 Dec, at Condo court, East Coast. ..."; one that stops: "... Wednesdays at 8:00 am
  #            from Wed 16 Dec to Wed 24 Feb, 11 lessons, at Condo court, East Coast. ...")
  # The coach's "Court or meeting point" follows the place, "at Kallang Tennis Centre · Court 3", because
  # the message goes to one family (question P25). GroupClasses::Share leaves it out: that one is posted in groups.
  module Share
    def self.call(link)
      lesson = link.first_lesson
      shown = WebAddress.shown(link.url)
      { url: link.url, shown: shown, code: link.display_code,
        heading: "#{Coach::LessonDetailLines.title(lesson)} with #{link.coach_profile.user.name}",
        message: "#{greeting(lesson)}, here's #{whose(lesson)} #{when_and_where(link, lesson)}. " \
                 "Check the details and confirm here: #{shown}" }
    end

    def self.greeting(lesson)
      lesson.payer ? "Hi #{Copy.first_name(lesson.payer.name)}" : "Hi"
    end

    # A parent reads "Chloe's"; a student their own "your".
    def self.whose(lesson)
      lesson.payer && lesson.learner.user_id != lesson.payer_id ? "#{Copy.first_name(lesson.learner.name)}'s" : "your"
    end

    def self.when_and_where(link, lesson)
      starts_at = lesson.starts_at.in_time_zone
      # A place the student chose can hold what they typed, such as a unit number: that stays on the page.
      place = link.place_chosen_by == "student" ? lesson.location_name : Places.line(lesson)
      if (series = link.recurring_series)
        ending = Series::Ending.summary(series, from: series.first_starts_at)
        run = ending ? Copy.run(ending.first_at, ending.last_at, ending.lessons) : "from #{Copy.day(starts_at)}"
        "weekly lesson with me: #{Copy.weekday_plural(starts_at.to_date.cwday)} at #{Copy.time(starts_at)} " \
          "#{run}#{", at #{place}" if place}"
      else
        "#{'next ' if had_one?(lesson)}lesson with me: #{Copy.day_time(starts_at)}#{" at #{place}" if place}"
      end
    end

    # Whether the coach has a lesson booked or taught with this student before this one. Somebody new may still
    # have been taught outside HiCoach, so the message doesn't call theirs a first lesson either.
    def self.had_one?(lesson)
      Lesson.where(coach_profile_id: lesson.coach_profile_id, learner_id: lesson.learner_id, status: %w[confirmed completed])
            .exists?(starts_at: ...lesson.starts_at)
    end

    private_class_method :greeting, :whose, :when_and_where, :had_one?
  end
end
