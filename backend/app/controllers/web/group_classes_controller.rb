module Web
  # A group class's link page, hicoach.app/g/CODE (spec, "Group classes"): the class and its prices,
  # signing in, and joining; afterwards who has a place and a way to cancel it, or why it closed. A
  # weekly class's link shows its next class to come, or with ?week= another week the student has a
  # place in. A full class has a waiting list.
  class GroupClassesController < BaseController
    self.tab = :lessons
    rate_limit to: REQUESTS_A_MINUTE, within: 1.minute, by: -> { request.remote_ip }, with: -> { slow_down }

    before_action :find_class
    before_action -> { ask_for_number(page_path) }
    before_action :turn_away

    # GET /g/:code
    def show
      @page = GroupClasses::Page.new(@group_class, current_user, now: Time.current, one_week: @week.present?)
      # A student in the class opening it after it was cancelled is when they saw it (LessonEvent).
      LessonEvent.seen!(@group_class, current_user) if current_user && @group_class.places.exists?(payer: current_user)
    end

    # POST /g/:code/join {myself, child_names: [], child_birth_years: [], pay}: pay "monthly" for a
    # weekly class with a monthly price; anything else pays for each class.
    def join
      return redirect_to(page_path) unless current_user

      result = GroupClasses::Join.new(@group_class, current_user, now: Time.current, myself: params[:myself],
                                                                  child_names: params[:child_names],
                                                                  child_birth_years: params[:child_birth_years],
                                                                  monthly: params[:pay] == "monthly").call
      joined(result)
    rescue Requests::Refused => e
      flash[:join_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/pay_monthly {learner_id}: someone in the weekly class changes to paying monthly.
    def pay_monthly
      return redirect_to(page_path) unless current_user

      joined(GroupClasses::Subscribe.new(@group_class, current_user, now: Time.current).switch(params[:learner_id]))
    rescue Requests::Refused => e
      flash[:leave_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/leave {learner_id, scope}: scope this_class, or every_week for a weekly class.
    def leave
      return redirect_to(page_path) unless current_user

      leave = GroupClasses::Leave.new(@group_class, current_user, learner_id: params[:learner_id], scope: params[:scope], now: Time.current)
      left = leave.call
      # What cancelling late costs is on the page itself (Page#late_lines), and so is until when someone
      # who stopped paying monthly keeps their place (Page#month_lines).
      flash[:left_notice] = leave.notice(left, stopped_monthly: params[:scope] == "every_week" && stopped_monthly?)
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:leave_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/wait {myself, child_names: [], child_birth_years: [], way}: joins the waiting list,
    # way "automatic" (Join automatically) or "tell_me" (Tell me when there's a place). What is open
    # already is given or said at once.
    def wait
      return redirect_to(page_path) unless current_user

      now = Time.current
      GroupClasses::JoinWaitingList.new(@group_class, current_user, now: now, way: params[:way], myself: params[:myself],
                                                                    child_names: params[:child_names],
                                                                    child_birth_years: params[:child_birth_years]).call
      GroupClasses::GivePlaces.new(@group_class, now: now).call
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:join_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/waiting_way {learner_id, way}: one of theirs in line changes how they wait. Someone
    # who now joins automatically has a place that is open at once.
    def waiting_way
      return redirect_to(page_path) unless current_user

      now = Time.current
      wait = GroupClasses::WaitingList.switch(@group_class, current_user, params[:learner_id], params[:way], now: now)
      GroupClasses::GivePlaces.new(@group_class, now: now).call
      flash[:wait_notice] = GroupClasses::WaitingList.way_notice(wait.reload, current_user)
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:leave_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/take {learner_id}: one of theirs in line takes a place that is open.
    def take
      return redirect_to(page_path) unless current_user

      wait = GroupClasses::GivePlaces.new(@group_class, now: Time.current).take(current_user, params[:learner_id])
      flash[:wait_notice] = GroupClasses::WaitingList.taken_notice(wait, current_user)
      redirect_to page_path
    rescue Requests::Refused => e
      flash[:leave_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/stop_waiting {learner_id}: leaves the waiting list.
    def stop_waiting
      return redirect_to(page_path) unless current_user

      if GroupClasses::WaitingList.leave(@group_class, current_user, params[:learner_id], now: Time.current)
        flash[:wait_notice] = GroupClasses::WaitingList::LEFT_NOTICE
      else
        flash[:leave_error] = Copy.refusal("class_not_in_line")
      end
      redirect_to page_path
    end

    private

    # The bank wants to approve the payment with the student: that page, which then finishes joining.
    def joined(result)
      return redirect_to(page_path) unless result.status == :needs_approval
      return redirect_to(month_payment_page_path(result.month.id, return_to: page_path)) if result.month

      redirect_to class_payment_page_path(result.place.id, return_to: page_path)
    end

    # Whether the learner who was just taken out of every week keeps a place for a month that is paid.
    def stopped_monthly?
      @group_class.group_class_series.members.monthly.where.not(leaves_on: nil).exists?(learner_id: params[:learner_id].to_s)
    end

    # The coach hid the class from this login (GroupClasses::Hiding): the booking page says it is no
    # longer available, and nothing about why.
    def turn_away
      return unless GroupClasses::Hiding.hidden_from?(@group_class, current_user, now: Time.current)

      flash[:class_gone] = Copy.refusal("class_gone")
      redirect_to "/#{@group_class.coach_profile.slug}"
    end

    def find_class
      series = GroupClassSeries.find_by_code(params[:code]) || GroupClass.find_by_code(params[:code])&.group_class_series
      @group_class = series ? series.class_to_show(Time.current) : GroupClass.find_by_code(params[:code])
      return not_found unless @group_class

      @week = week_of(series) if series && params[:week].present?
      @group_class = @week if @week
    end

    # Another week of the weekly class, when the student has a place in it.
    def week_of(series)
      week = series.group_classes.where(status: "open").find_by(starts_at: series.starts_at_on(Date.iso8601(params[:week].to_s)))
      week if week && week != @group_class && current_user && Family.places(current_user).confirmed.exists?(group_class: week)
    rescue Date::Error
      nil
    end

    def page_path = @week ? GroupClasses::Page.week_path(@week) : "/g/#{@group_class.shared_code}"
  end
end
