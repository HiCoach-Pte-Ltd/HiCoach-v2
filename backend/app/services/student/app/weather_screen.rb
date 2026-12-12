module Student
  module App
    # Reporting weather in the app (piece A10, 1): hicoach.app/home/lessons/<id>/weather (WeatherPage), every
    # sentence and label as it writes it, with the top of the lesson's own screen (LessonPage) so the app can
    # say which lesson it is. Before the lesson starts it asks the coach to cancel for the weather and has no
    # times; during the lesson it asks when weather stopped play.
    class WeatherScreen
      def initialize(lesson, user, now:)
        @lesson = lesson
        @page = WeatherPage.new(lesson, now: now)
        @lesson_page = LessonPage.new(lesson, user, now: now)
      end

      def call
        coach = @lesson_page.coach
        { id: @lesson.id, when: @lesson_page.heading, about: @lesson_page.about, who: @lesson_page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: @lesson_page.coach_name, first_name: @lesson_page.coach_first_name,
                   photo_url: @lesson_page.coach_photo_url },
          title: @page.title, before_start: @page.before_start?, intro_lines: @page.intro_lines,
          choices: @page.choices.map { { value: _1.value, label: _1.label } }, button: @page.button, back_label: @page.keep_label }
      end

      # What the app shows once the report is made: hicoach.app's notice and the lesson's page as GET
      # /api/v1/student/lessons/:id.
      def self.sent(lesson, user, now:)
        lesson = LessonPage.find(user, lesson.id)
        { notice: WeatherPage.done_notice(lesson), lesson: LessonScreen.new(LessonPage.new(lesson, user, now: now), user, now: now).call }
      end
    end
  end
end
