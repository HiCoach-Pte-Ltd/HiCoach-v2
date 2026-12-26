module Web
  # "Holidays", hicoach.app/account/holidays (spec, "Student holidays", 9 Dec 2026): the student
  # sets the dates they, or their children, are away. A review page says what the holiday changes
  # before it is set. Signed out, the page shows the sign-in buttons.
  class HolidaysController < BaseController
    self.tab = :account
    PATH = ::Student::HolidaysPage::PATH

    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { visitor }, with: -> { slow_down }

    before_action -> { ask_for_number(PATH) }
    before_action -> { redirect_to(PATH) unless current_user }, except: :index
    before_action :find_holiday, only: %i[remove_review remove change_review change]
    # The holiday, or the child, was removed by another request after it was found here.
    rescue_from(ActiveRecord::RecordNotFound) do |e|
      redirect_to PATH, notice: Copy.refusal(e.model == "Learner" ? "child_not_found" : "holiday_gone")
    end

    # GET /account/holidays
    def index
      @page = ::Student::HolidaysPage.new(current_user, now: Time.current, ticked: flash[:ticked]) if current_user
    end

    # GET /account/holidays/review {starts_on, ends_on, learner_ids[]}: asks first, and says what
    # the holiday changes.
    def review
      now = Time.current
      plan = ::StudentHolidays::Plan.new(current_user, learners: learners, starts_on: date(:starts_on), ends_on: date(:ends_on), now: now)
      plan.validate!
      @review = ::Student::HolidayReview.new(plan, current_user, now: now)
    rescue Requests::Refused => e
      back_with(e)
    end

    # POST /account/holidays {starts_on, ends_on, learner_ids[]}
    def create
      dates = { starts_on: date(:starts_on), ends_on: date(:ends_on) }
      set = ::StudentHolidays::Set.new(current_user, learners: learners, **dates, now: Time.current, shown: params[:shown]&.to_s)
      again = nil
      once(done: -> { again = sent_again.holiday(learners, **dates, now: Time.current) }) { set.call }
      flash[:notice] = ::Student::HolidaysPage.set_notice(again || set.plan)
      redirect_to PATH
    rescue Requests::Refused => e
      return back_with(e) unless e.code == Shown::CODE

      # The review again, with what it does now, so one more press is enough.
      flash[:review_error] = e.message
      redirect_to "#{PATH}/review?#{{ starts_on: params[:starts_on], ends_on: params[:ends_on], learner_ids: ticked }.to_query}"
    end

    # GET /account/holidays/:id/remove: asks first, and says which lessons come back.
    def remove_review = review_change(nil)

    # POST /account/holidays/:id/remove
    def remove = make_change(nil)

    # GET /account/holidays/:id/change {starts_on, ends_on}: asks first.
    def change_review = review_change([ date(:starts_on), date(:ends_on) ])

    # POST /account/holidays/:id/change {starts_on, ends_on}
    def change = make_change([ date(:starts_on), date(:ends_on) ])

    private

    # A holiday of the login's or a child's, also one a coach set; anyone else's is "not found". Removing one that
    # isn't there goes back to the list, which says so: pressed again after a lost answer, it is what they wanted.
    def find_holiday
      @holiday = ::StudentHolidays.find(current_user, params[:id])
      return redirect_to(PATH, notice: Copy.refusal("holiday_gone")) if @holiday.nil? && action_name == "remove"

      not_found(title: "This holiday isn't on your list any more", line: "It may have been removed since you opened the page.",
                way_on: [ ::Student::HolidaysPage::PATH, "Your holidays" ]) unless @holiday
    end

    def review_change(dates)
      now = Time.current
      change = ::StudentHolidays::Change.new(@holiday, by: current_user, now: now, dates: dates).preview
      @review = ::Student::HolidayChangeReview.new(change, current_user, now: now)
      @path = request.path
      render :change_review
    rescue Requests::Refused => e
      # Back to the holiday's row, open on the reason beside its dates, with the dates typed.
      flash[:holiday_error] = e.message
      flash[:holiday_error_id] = @holiday.id
      if dates
        flash[:change_starts_on] = params[:starts_on].to_s.first(10)
        flash[:change_ends_on] = params[:ends_on].to_s.first(10)
      end
      redirect_to "#{PATH}#row-#{@holiday.id}"
    end

    def make_change(dates)
      change = ::StudentHolidays::Change.new(@holiday, by: current_user, now: Time.current, dates: dates,
                                                       seen: params.values_at(:seen_starts_on, :seen_ends_on),
                                                       shown: params[:shown]&.to_s).call
      flash[:notice] = ::Student::HolidaysPage.changed_notice(change)
      redirect_to PATH
    rescue Requests::Refused => e
      if e.code == Shown::CODE
        flash[:review_error] = e.message
        return redirect_to("#{request.path}?#{params.permit(:starts_on, :ends_on).to_query}")
      end

      flash[:holiday_error] = e.message
      flash[:holiday_error_id] = @holiday.id
      redirect_to "#{PATH}#row-#{@holiday.id}"
    end

    def learners = ::StudentHolidays.away(current_user, ticked)

    def ticked = Array(params[:learner_ids]).map(&:to_s)

    # A Date, or nil for anything that isn't one (the plan refuses it).
    def date(name)
      Date.iso8601(params[name].to_s)
    rescue ArgumentError
      nil
    end

    # Back to the form, which is under the list, with the reason and what was typed.
    def back_with(error)
      flash[:error] = error.message
      flash[:error_field] = ::Student::HolidaysPage.field(error.code)
      flash[:starts_on] = params[:starts_on].to_s.first(10)
      flash[:ends_on] = params[:ends_on].to_s.first(10)
      flash[:ticked] = ticked.first(20)
      redirect_to "#{PATH}#add-holiday"
    end
  end
end
