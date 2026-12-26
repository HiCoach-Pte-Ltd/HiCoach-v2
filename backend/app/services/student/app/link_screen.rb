module Student
  module App
    # A lesson, or a weekly lesson, the coach sent, as the app shows it (spec, "A lesson the coach sends,
    # 11 Dec 2026"): hicoach.app's link page (LessonLinks::Page), every sentence as it writes it, shaped
    # like a lesson's own page (LessonScreen) where it fits. state is the page's: waiting, other_account,
    # confirmed, booked, taken, declined, expired or cancelled (yours for the coach who sent it).
    # question, buttons, accept and decline are there only while this login may answer it. accept is what the
    # app asks for before Accept (the page's confirm form: name, birth year, place) or, in blocked, why it can't
    # yet and which hicoach.app page does it. lesson opens the lesson once this login accepted it. web_url is the
    # link's page on hicoach.app; chat_url the chat with the coach there, until the app has its own (piece A8).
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
          accept: (accept if waiting?), decline: (decline if waiting?), lesson: lesson, web_url: @link.url, chat_url: chat_url }
      end

      private

      def waiting? = @page.state == :waiting

      def lesson
        id = @page.lesson_to_see_id
        { id: id, label: "See the lesson" } if id
      end

      # nil when the chat can't be opened any more (the coach's account is shut): the app then shows no Message.
      def chat_url = (WebAddress.url(@page.chat_path.delete_prefix("/")) if @page.chat_path)

      def lines
        [ @page.intro, (@page.confirmed_line if @page.state == :confirmed), *([ *@page.weeks_off.map(&:line), @page.ends_line, @page.surcharge_line ] if details?),
          *([ @page.other_plans_line, @page.hold_line ] if waiting?) ].compact
      end

      # The website shows the lesson's details only while it is open, or booked for this login.
      def details? = @page.details?

      def rows
        return [] unless details?

        @page.rows.map { |label, value| { label: label, value: value, maps_url: (Places.maps_url(@lesson) if label == "Place") } }
      end

      def notes
        return [] unless %i[waiting yours confirmed].include?(@page.state) && @page.note_for_student

        [ { label: @page.note_label, text: @page.note_for_student } ]
      end

      NAME_MAX = LessonLinks::Confirm::NAME_MAX

      # The confirm form's inputs, each nil when the page doesn't ask for it, as the website's form shows them.
      def accept
        { api_path: "/api/v1/student/lesson_links/#{@link.display_code}/accept", blocked: blocked,
          shown_cents: @page.shown_cents, shown: @page.shown, name: (name if @page.needs_name?), birth_year: (birth_year if @page.needs_birth_year?),
          place: (place if @page.needs_place?) }
      end

      def name
        { label: @page.name_label, hint: @page.name_hint, value: @page.default_name, max_length: NAME_MAX }
      end

      def birth_year = { label: LessonLinks::Page::BIRTH_YEAR_LABEL, years: @page.birth_years }

      # search: pick from Google's suggestions (GET /api/v1/places, then place_path); otherwise type it as location_name.
      def place
        picked = @page.picked_place
        { label: LessonLinks::Page::PLACE_LABEL, search: @page.place_search?, hint: (@page.place_hint if picked.nil?),
          picked: (picked && { name: @lesson.location_name, address: picked.address }),
          type_hint: "For example, Condo court, East Coast", detail_label: Places::Choice::DETAIL_LABEL,
          detail_max_length: Places::Choice::DETAIL_MAX, place_path: "/api/v1/student/lesson_links/#{@link.display_code}/place" }
      end

      # What stops this login accepting for now, with the page that fixes it (hicoach.app's, or HiCoach's
      # WhatsApp chat); nil when nothing does.
      def blocked
        if @page.stopped?
          { line: Copy.refusal("account_stopped"), button: WhatsappNumber::MESSAGE_HICOACH, web_url: WhatsappNumber.hicoach_url }
        elsif @page.owes? then { line: LessonLinks::Page::OWES_LINE, button: CardPage::OWED_BUTTON, web_url: card_url }
        elsif @page.card_missing? then { line: LessonLinks::Page::CARD_LINE, button: @page.add_card_button, web_url: card_url }
        end
      end

      def card_url = WebAddress.url(@page.card_page.delete_prefix("/"))

      def decline
        { question: @page.decline_question, line: @page.decline_line, button: LessonLinks::Page::DECLINE_BUTTON,
          keep: LessonLinks::Page::KEEP_BUTTON, shown: @page.decline_shown }
      end
    end
  end
end
