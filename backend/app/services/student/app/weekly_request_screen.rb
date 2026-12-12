module Student
  module App
    # A weekly request's own page in the app, shaped like a lesson's (LessonScreen) so the app shows both with the
    # same widgets. It is hicoach.app's page (WeeklyRequestPage), every sentence as it writes it, except that
    # "Your lessons" is the app's Lessons tab; the weekday, length and whose lesson it is are at the top and not
    # said again in the rows.
    class WeeklyRequestScreen
      AT_TOP = %w[When Length For].freeze

      def initialize(page, user)
        @page = page
        @series = page.series
        @user = user
      end

      def call
        coach = @page.coach
        { id: @series.id, status: @page.status_word, booked: %w[active ended].include?(@series.status), when: row("When"),
          title: @page.title, who: [ Words.who(@series.learner, @user), row("Length") ].compact.join(", "),
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          alerts: [], lines: [ @page.intro(lessons: "the Lessons tab") ],
          rows: @page.rows.reject { AT_TOP.include?(_1.first) }.map { |label, value| { label: label, value: value, maps_url: nil } },
          notes: [ ({ label: "From you", text: @page.note_for_coach } if @page.note_for_coach) ].compact,
          buttons: { take_back: (LessonPage::TAKE_BACK_LABEL if @page.take_back_path) } }
      end

      private

      def row(label) = @page.rows.assoc(label)&.last
    end
  end
end
