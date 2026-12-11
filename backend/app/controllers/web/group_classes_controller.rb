module Web
  # A group class's link page, hicoach.app/g/CODE (spec, "Group classes"): the class and its prices,
  # signing in, and joining; afterwards who has a place and a way to cancel it, or why it closed. A
  # weekly class's link shows its next class to come.
  class GroupClassesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_class
    before_action -> { ask_for_number(page_path) }

    # GET /g/:code
    def show
      @page = GroupClasses::Page.new(@group_class, current_user, now: Time.current)
      # A student in the class opening it after it was cancelled is when they saw it (LessonEvent).
      LessonEvent.seen!(@group_class, current_user) if current_user && @group_class.places.exists?(payer: current_user)
    end

    # POST /g/:code/join {myself, child_names: [], child_birth_years: []}
    def join
      return redirect_to(page_path) unless current_user

      result = GroupClasses::Join.new(@group_class, current_user, now: Time.current, myself: params[:myself],
                                                                  child_names: params[:child_names],
                                                                  child_birth_years: params[:child_birth_years]).call
      # The bank wants to approve the hold with the student: that page, which then finishes joining.
      return redirect_to(class_payment_page_path(result.place.id, return_to: page_path)) if result.status == :needs_approval

      redirect_to page_path
    rescue Requests::Refused => e
      flash[:join_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/leave {learner_id, scope}: scope this_class, or every_week for a weekly class.
    def leave
      return redirect_to(page_path) unless current_user

      GroupClasses::Leave.new(@group_class, current_user, learner_id: params[:learner_id], scope: params[:scope], now: Time.current).call
      # What cancelling late costs is on the page itself (Page#late_lines).
      flash[:left_notice] = params[:scope] == "every_week" ? "The entire series is cancelled." : "The place is cancelled."
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:leave_error] = e.message
      redirect_to page_path
    end

    private

    def find_class
      series = GroupClassSeries.find_by_code(params[:code]) || GroupClass.find_by_code(params[:code])&.group_class_series
      @group_class = series ? series.class_to_show(Time.current) : GroupClass.find_by_code(params[:code])
      not_found unless @group_class
    end

    def page_path = "/g/#{@group_class.shared_code}"
  end
end
