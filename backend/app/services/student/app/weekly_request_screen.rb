module Student
  module App
    # A weekly request's own page in the app, shaped like a lesson's (LessonScreen) so the app shows both with the
    # same widgets. It is hicoach.app's page (WeeklyRequestPage), every sentence as it writes it, except that
    # "Your lessons" is the app's Lessons tab; the weekday, length and whose lesson it is are at the top and not
    # said again in the rows.
    class WeeklyRequestScreen
      def initialize(page, user)
        @page = page
        @series = page.series
        @user = user
      end

      def call
        coach = @page.coach
        { id: @series.id, status: @page.status_word, tone: @page.status_tone, booked: %w[active ended].include?(@series.status), when: @page.heading,
          title: @page.about, who: @page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          alerts: [], lines: [ @page.intro(lessons: "the Lessons tab") ],
          rows: @page.fact_rows.map { |label, value| { label: label, value: value, maps_url: nil } },
          other_times: Changes.other_times(@page),
          notes: @page.notes.map { |label, text| { label: label, text: text } },
          buttons: { message: (LessonPage::MESSAGE_LABEL if @page.chat_path), coach_page: (@page.coach_page_label if @page.coach_page_path),
                     take_back: (LessonPage::TAKE_BACK_LABEL if @page.take_back_path) } }
      end
    end
  end
end
