module Student
  module App
    # Another time for a skipped week in the app (piece A9, 4): hicoach.app/home/weeks/<id> (SkippedWeekPage),
    # every sentence and label as it writes it. The times have the move sheet's shape (Changes.move_sheet), with
    # the suggestions first as a day of their own, so the app picks them with the same widgets.
    class SkippedWeekScreen
      def initialize(page, user)
        @page = page
        @week = page.week
        @user = user
      end

      def call
        series = @week.series
        coach = series.coach_profile
        days = @page.days
        { id: @week.id, title: @page.title, when: Copy.day_time(@week.starts_at),
          who: [ Words.who(series.learner, @user), Copy.duration(series.duration_minutes) ].compact.join(", "),
          coach: { id: coach.id, slug: coach.slug, name: coach.user.name, first_name: @page.coach_first_name, photo_url: coach.photo_link },
          intro_lines: @page.intro_lines, one_time: @page.one_time?, max_times: @page.limit,
          suggested: (day(@page.suggestions_label, @page.suggestions) if @page.suggestions.any?),
          days: days.map { day(_1.label, _1.slots) }, fold: MovePage.fold(days),
          none_line: (@page.none_line if days.empty?), message_label: (@page.message_label if days.empty?),
          note_label: (@page.note_label if days.any?), note_max: @page.note_max, button: (@page.button if days.any?),
          back_label: @page.back_label }
      end

      # What the app shows once it is asked: hicoach.app's notice, the booking's page as GET
      # /api/v1/student/lessons/:id, and the hold the bank wants approved, as booking answers it.
      def self.sent(result, user, now:)
        lesson = LessonPage.find(user, result.lesson.id)
        { notice: SkippedWeekPage.sent_notice(lesson), lesson: LessonScreen.new(LessonPage.new(lesson, user, now: now), user, now: now).call,
          approve: (Booking.approve(lesson, user, now: now) if result.approve) }
      end

      private

      def day(label, slots) = { label: label, slots: slots.map { { label: _1.label, value: _1.value, note: _1.note } } }
    end
  end
end
