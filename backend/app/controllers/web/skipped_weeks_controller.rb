module Web
  # A skipped week's page, hicoach.app/home/weeks/<id> (spec, "Picking another time for a skipped
  # week", 9 Dec 2026): the student picks one or more of the coach's free times for it, and the coach
  # accepts one. One of the login's own that can't have another time picked any more says so;
  # any other is not found. The same form sent twice opens the request the first one made
  # (SkippedWeeks::Ask.made_before).
  class SkippedWeeksController < BaseController
    self.tab = :lessons
    self.form_comes_back = %w[create]
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(week_path) }
    before_action :find_week
    rescue_from ::Requests::Refused, with: :refused

    # GET /home/weeks/:id
    def show
      @page = ::Student::SkippedWeekPage.new(@week, current_user, now: Time.current)
    end

    # POST /home/weeks/:id {times: [ISO 8601], note, shown_cents}
    def create
      refuse_closed!
      note = text_param(:note)
      sent(::SkippedWeeks::Ask.new(current_user, @week, times: times, note: note, shown_cents: params[:shown_cents], now: Time.current).call)
    rescue ::Requests::Refused => e
      # The first of two presses was still being saved when this one looked for the week.
      raise unless e.code == "week_not_open" && pressed_again
    end

    private

    # Also a second press, when the first one's card stopped it (SkippedWeeks::Ask.made_before).
    def refused(error)
      flash[:error] = error.message
      # card_still_checked: the week's page is closed while the first press's request is there, and Home has the lessons.
      return redirect_to("/home") if %w[week_not_open card_still_checked].include?(error.code)

      # The page again, with the note and the times that can still be had as they were.
      flash[:note] = text_param(:note).to_s.first(::SkippedWeeks::Ask::NOTE_MAX).presence
      flash[:times] = times.compact.first(::SkippedWeeks::Ask::MAX_TIMES).map { _1.in_time_zone.iso8601 }.presence
      redirect_to week_path
    end

    def find_week
      return go_sign_in unless current_user

      @week = ::SkippedWeeks.find(current_user, params[:id], now: Time.current)
      return if @week || (request.post? && pressed_again)
      return not_yours("lesson") unless ::SkippedWeeks.family_week?(current_user, params[:id])

      not_found(title: Copy.refusal("week_not_open").delete_suffix("."), line: "Your lessons show what is booked.")
    end

    def times = @times ||= ::Student::SkippedWeekPage.times_sent(params[:times])

    def pressed_again
      result = ::SkippedWeeks::Ask.made_before(current_user, params[:id], times: times)
      sent(result) if result
    end

    def sent(result)
      lesson_path = "/home/lessons/#{result.lesson.id}"
      # The bank wants to approve a hold with them: that page first, then the lesson's own page.
      return redirect_to(payment_page_path(result.lesson.id, return_to: lesson_path)) if result.approve

      flash[:notice] = ::Student::SkippedWeekPage.sent_notice(result.lesson, phone: told_on_phone?)
      redirect_to lesson_path
    end

    def week_path = "/home/weeks/#{params[:id]}"
  end
end
