module Student
  module App
    # A lesson, or a weekly lesson, the coach sent, as the app shows it (spec, "A lesson the coach sends,
    # 11 Dec 2026"): hicoach.app's link page (LessonLinks::Page), every sentence as it writes it, shaped
    # like a lesson's own page (LessonScreen) where it fits. state is the page's: waiting, other_account,
    # confirmed, booked, taken, declined, expired or cancelled (yours for the coach who sent it).
    # question, buttons and decline are there only while this login may answer it. web_url is the link's page
    # on hicoach.app, where it is accepted until the app does it itself; chat_url the chat with the coach there,
    # until the app has its own (piece A8).
    class LinkScreen
      def initialize(page)
        @page = page
        @link = page.link
        @lesson = page.lesson
      end

      def call
        coach = @page.coach
        { code: @link.display_code, state: @page.state.to_s, weekly: !@link.recurring_series_id.nil?, title: @page.title,
          when: @page.when_line,
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          question: (@page.accept_question if waiting?),
          lines: lines, rows: rows, notes: notes, payment_line: (@page.payment_line.presence if waiting?),
          buttons: { accept: (@page.confirm_button if waiting?), decline: (LessonLinks::Page::DECLINE_BUTTON if waiting?),
                     message: @page.message_label },
          decline: (decline if waiting?), web_url: @link.url, chat_url: WebAddress.url(@page.chat_path.delete_prefix("/")) }
      end

      private

      def waiting? = @page.state == :waiting

      def lines
        [ @page.intro, (@page.confirmed_line if @page.state == :confirmed), *([ @page.ends_line, @page.surcharge_line ] if details?),
          (@page.hold_line if waiting?) ].compact
      end

      # The website shows the lesson's details only while it is open, or booked for this login.
      def details? = %i[waiting yours other_account confirmed].include?(@page.state)

      def rows
        return [] unless details?

        @page.rows.map { |label, value| { label: label, value: value, maps_url: (Places.maps_url(@lesson) if label == "Place") } }
      end

      def notes
        return [] unless %i[waiting yours confirmed].include?(@page.state) && @page.note_for_student

        [ { label: "From #{@page.coach_first_name}", text: @page.note_for_student } ]
      end

      def decline
        { question: @page.decline_question, line: @page.decline_line, button: LessonLinks::Page::DECLINE_BUTTON,
          keep: LessonLinks::Page::KEEP_BUTTON }
      end
    end
  end
end
