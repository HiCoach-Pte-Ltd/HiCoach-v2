module Student
  module App
    # Reporting that the coach didn't show up, in the app (piece A10, 2): hicoach.app/home/lessons/<id>/no-show
    # (NoShowPage), every sentence and label as it writes it, with the top of the lesson's own screen (LessonPage)
    # so the app can say which lesson it is.
    class NoShowScreen
      def initialize(lesson, user, now:)
        @lesson = lesson
        @page = NoShowPage.new(lesson, user)
        @lesson_page = LessonPage.new(lesson, user, now: now)
      end

      def call
        coach = @lesson_page.coach
        { id: @lesson.id, when: @lesson_page.heading, about: @lesson_page.about, who: @lesson_page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: @lesson_page.coach_name, first_name: @lesson_page.coach_first_name,
                   photo_url: @lesson_page.coach_photo_url },
          title: @page.title, intro_lines: @page.intro_lines, button: @page.button, back_label: @page.keep_label }
      end

      # What the app shows once the report is made or taken back: hicoach.app's notice and the lesson's page as
      # GET /api/v1/student/lessons/:id.
      def self.done(lesson, user, notice:, now:)
        lesson = LessonPage.find(user, lesson.id)
        { notice: notice, lesson: LessonScreen.new(LessonPage.new(lesson, user, now: now), user, now: now).call }
      end
    end
  end
end
