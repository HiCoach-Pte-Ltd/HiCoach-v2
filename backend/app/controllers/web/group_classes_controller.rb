module Web
  # A group class's link page, hicoach.app/g/CODE (spec, "Group classes"): the class and its prices,
  # signing in, and joining; afterwards who has a place, or why it closed. A weekly class's link
  # shows its next class to come.
  class GroupClassesController < BaseController
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_class
    before_action -> { ask_for_number(page_path) }

    # GET /g/:code
    def show
      @page = GroupClasses::Page.new(@group_class, current_user, now: Time.current)
    end

    # POST /g/:code/join {myself, child_names: []}
    def join
      return redirect_to(page_path) unless current_user

      GroupClasses::Join.new(@group_class, current_user, now: Time.current, myself: params[:myself],
                                                         child_names: params[:child_names]).call
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:join_error] = e.message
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
