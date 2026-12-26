module Student
  module App
    # A lesson's own page in the app. It is hicoach.app's page (LessonPage) with fewer words: the day, the
    # length and whose lesson it is are at the top and not said again below.
    class LessonScreen
      def initialize(page, user, now:)
        @page = page
        @lesson = page.lesson
        @user = user
        @now = now
      end

      def call
        approve_line, lost_hold_line, booking_line = @page.approve_line, @page.lost_hold_line, @page.approve_booking_line
        { id: @lesson.id, status: @page.status_word, tone: @page.status_tone, booked: @page.booked?, when: @page.heading, title: @page.about,
          who: @page.who_line,
          coach: { id: coach.id, slug: coach.slug, name: @page.coach_name, first_name: @page.coach_first_name, photo_url: @page.coach_photo_url },
          alerts: [ approve_line, lost_hold_line, booking_line, @page.add_card_line, @page.out_of_reach_alert, @page.owed_line ].compact,
          approve: approve(lost_hold_line, approve_line || (booking_line unless @page.other_payer)),
          lines: [ @page.intro, @page.weather_line, @page.no_show_line, @page.make_up_line ].compact,
          rows: @page.rows.map { |label, value| { label: label, value: value, maps_url: (@page.maps_url if label == "Place") } },
          notes: notes, buttons: Changes.buttons(@page), **({ take_back_shown: Requests::TakeBack.shown(@lesson) } if @page.take_back_path), coach_request: Changes.coach_request(@page.request_card),
          own_request: Changes.own_request(@page.own_request_card), other_times: Changes.other_times(@page, week: @page.skipped_week), report_weather: report_weather,
          report_no_show: report_no_show, take_back_no_show: take_back_no_show,
          disagreement: DisagreementScreen.box(@page.disagreement, @lesson), report_disagreement: report_disagreement,
          add_disagreement_files: add_disagreement_files, review: App::Home.review(@page.review_link, coach) }
      end

      private

      def coach = @page.coach

      # The button under the alerts, as hicoach.app's lesson page has one under each, with the approval screen it
      # opens (the payments API): "Fix the payment" for a hold lost close to the lesson, else "Approve the payment".
      # For a lesson still owed for, "See what's owed" opens "Your card" (CardScreen).
      # nil without an alert, and for the other parent, whose booking line only says who approves. Takes the
      # alert lines call already worked out.
      def approve(lost_hold_line, approve_line)
        label = if lost_hold_line then LessonPage::FIX_LABEL
        elsif approve_line then LessonPage::APPROVE_LABEL
        end
        if label && @page.may_pay? then { label: label, api_path: PaymentScreen.path(@lesson) }
        elsif @page.owed_line then { label: CardPage::OWED_BUTTON, api_path: CardScreen::PATH }
        end
      end

      # "Report weather" while hicoach.app's lesson page shows it (from 1.5 hours before the lesson until it
      # ends, once), with the screen it opens (WeatherScreen); else nil.
      def report_weather
        { label: LessonPage::WEATHER_LABEL, api_path: "/api/v1/student/lessons/#{@lesson.id}/weather" } if @page.weather_path
      end

      # "My coach didn't show up" while hicoach.app's lesson page shows it (from 10 minutes into the lesson until it
      # ends), with the screen it opens (NoShowScreen); else nil.
      def report_no_show
        { label: LessonPage::NO_SHOW_LABEL, api_path: no_show_api_path } if @page.no_show_path
      end

      # Taking the report back while the coach hasn't answered: "Daniel is here now", or "Daniel did come" after the
      # lesson's end, as hicoach.app's lesson page has it; else nil.
      def take_back_no_show
        { label: @page.no_show_take_back_label, api_path: "#{no_show_api_path}/take_back" } if @page.no_show_take_back_path
      end

      def no_show_api_path = "/api/v1/student/lessons/#{@lesson.id}/no_show"

      # "Report" (or "Send your side" once the coach has written) while hicoach.app's lesson page offers it: from the
      # lesson's end for 48 hours, from a charged cancellation the coach made until 48 hours after the lesson's end,
      # never while a report waits for the coach; with the screen it opens (DisagreementScreen); else nil.
      def report_disagreement
        { label: @page.disagreement.open_label, api_path: DisagreementScreen.api_path(@lesson) } if @page.disagree_path
      end

      # "Add photos or PDFs" to the words this side sent, until HiCoach decides, as hicoach.app's lesson page has it;
      # it opens the same screen. Else nil.
      def add_disagreement_files
        { label: Disagreements::Page::FILES_LABEL, api_path: DisagreementScreen.api_path(@lesson) } if @page.add_files_path
      end

      def notes = @page.notes.map { |label, text| { label: label, text: text } }
    end
  end
end
