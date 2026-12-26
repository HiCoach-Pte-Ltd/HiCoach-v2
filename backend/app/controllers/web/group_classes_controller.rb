module Web
  # A group class's link page, hicoach.app/g/CODE (spec, "Group classes"): the class and its prices,
  # signing in, and joining; afterwards who has a place and a way to cancel it, or why it closed. A
  # weekly class's link shows its next class to come, or with ?week= another week the student has a
  # place in. A full class has a waiting list.
  class GroupClassesController < BaseController
    self.tab = :lessons
    self.form_comes_back = %w[join wait]
    limit_open_pages
    helper_method :signed_in_path

    before_action :find_class
    before_action :find_shown_class, only: %i[leave wait wait_way stop_waiting], if: :current_user
    before_action -> { ask_for_number(page_path) }
    before_action :turn_away

    # GET /g/:code
    def show
      GroupClasses::GivePlaces.page_opened(@group_class, current_user) if current_user
      @page = GroupClasses::Page.new(@group_class, current_user, now: Time.current, one_week: @week.present?)
      @other_week_line = other_week_line
      # The way to change a declined card is by its message, and who was picked is there again after it.
      flash.keep(:who_sent) if flash[:join_card_declined]
      # A student in the class opening it after it was cancelled is when they saw it (LessonEvent).
      LessonEvent.seen!(@group_class, current_user) if current_user && @group_class.places.exists?(payer: current_user)
    end

    # POST /g/:code/join {myself, children: [], child_names: [], child_birth_years: [], shown, shown_card}: children are the names
    # ticked, child_names those typed in. A page from before monthly
    # payments were taken out can still send pay "monthly": it is refused, so nobody who chose a month
    # is joined paying for each class.
    def join
      return redirect_to(page_path) unless current_user

      refuse_closed!
      raise Requests::Refused.new("class_not_monthly", Copy.refusal("class_not_monthly")) if params[:pay] == "monthly"

      result = GroupClasses::Join.new(@group_class, current_user, now: Time.current, myself: params[:myself],
                                                                  child_names: child_names,
                                                                  child_birth_years: params[:child_birth_years],
                                                                  one_week: params[:one_week], one_week_class: params[:one_week_class],
                                                                  shown: text_param(:shown), shown_card: text_param(:shown_card)).call
      joined(result)
    rescue Requests::Refused => e
      keep_who
      flash[:join_error] = e.message
      flash[:join_card_declined] = true if e.code == "card_declined"
      redirect_to page_path
    end

    # POST /g/:code/leave {learner_id, scope, class_id, shown_cost: {scope => cost}}: scope this_class, or every_week for a
    # weekly class. Sent again, nothing more is given up or charged, and it says that it is cancelled already. wait, wait_way
    # and stop_waiting sent again say what they said the first time, as in the app (Api::V1::Student::GroupClassesController).
    def leave
      return redirect_to(page_path) unless current_user

      shown_cost = params[:shown_cost]
      leave = GroupClasses::Leave.new(@group_class, current_user, learner_id: params[:learner_id], scope: params[:scope], now: Time.current,
                                                                  shown_cost: (shown_cost[params[:scope].to_s] if shown_cost.respond_to?(:permit)))
      say_left(leave, leave.call)
    rescue Requests::Refused => e
      left = leave.given_up
      return say_left(leave, left, already: true) if left

      flash[:leave_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/wait {way, shown, shown_card, and who as for join}: joins the waiting list, way "automatic" or "tell". What is open already is given at once, or told of.
    def wait
      return redirect_to(page_path) unless current_user

      refuse_closed!
      now = Time.current
      joining = GroupClasses::JoinWaitingList.new(@group_class, current_user, way: params[:way].to_s, now: now, myself: params[:myself],
                                                                              child_names: child_names,
                                                                              child_birth_years: params[:child_birth_years], shown: text_param(:shown), shown_card: text_param(:shown_card))
      joining.call
      GroupClasses::GivePlaces.new(@group_class, now: now).call
      redirect_to page_path
    rescue Requests::Refused => e
      return redirect_to(page_path) if e.code == "class_in_line" && joining.in_line_already?

      keep_who
      flash[:join_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/wait_way {learner_id, way, shown}: someone in line changes to the other way. A place that
    # is open is theirs at once when they now join automatically.
    def wait_way
      return redirect_to(page_path) unless current_user

      now = Time.current
      GroupClasses::WaitingList.change_way(@group_class, current_user, params[:learner_id], way: params[:way].to_s, now: now, shown: text_param(:shown))
      GroupClasses::GivePlaces.new(@group_class, now: now).call
      flash[:wait_notice] = GroupClasses::WaitingList.way_notice(@group_class, params[:way], current_user, params[:learner_id], now: Time.current)
      redirect_to page_path
    rescue Requests::Refused => e
      given = e.code == "class_not_in_line" && params[:way] == "automatic" && GroupClasses::WaitingList.given?(@group_class, current_user, params[:learner_id])
      given ? flash[:wait_notice] = GroupClasses::WaitingList.way_notice(@group_class, params[:way], current_user, params[:learner_id], now: Time.current) : flash[:join_error] = e.message
      redirect_to page_path
    end

    # POST /g/:code/stop_waiting {learner_id}: leaves the waiting list.
    def stop_waiting
      return redirect_to(page_path) unless current_user

      if GroupClasses::WaitingList.leave(@group_class, current_user, params[:learner_id], now: Time.current) ||
         GroupClasses::WaitingList.left?(@group_class, current_user, params[:learner_id])
        flash[:wait_notice] = GroupClasses::WaitingList::LEFT_NOTICE
      else
        flash[:leave_error] = Copy.refusal("class_not_in_line")
      end
      redirect_to page_path
    end

    private

    # The children typed in, whose birth years are sent in the same order, then those ticked.
    def child_names = Array(params[:child_names]) + Array(params[:children])

    # Who a refused form was for, and which way to wait was picked, so the page shows it as it was sent: most
    # of all that the login wasn't ticked, or sending it again would book them a place too. Cut to what the
    # form has room for: it is kept in the session's cookie.
    def keep_who
      names, years = [ params[:child_names], params[:child_birth_years] ].map do |sent|
        Array(sent).first(GroupClasses::Page::CHILD_FIELDS).map { _1.to_s.first(GroupClasses::Join::NAME_MAX) }
      end
      ticked = Children.acting_for(current_user).map(&:name) & Array(params[:children])
      flash[:who_sent] = { "myself" => params[:myself].present?, "children" => ticked, "names" => names, "years" => years,
                           "way" => params[:way].presence_in(GroupClassWait::WAYS) }.compact
    end

    # What cancelling late costs is on the class's page itself (Page#late_lines), and so is until when someone who leaves a
    # class they paid a month of keeps their place (Page#month_lines). The page that opens now can be another week's.
    def say_left(leave, left, already: false)
      day = @group_class.starts_at.in_time_zone.to_date.iso8601
      shown = GroupClasses::Linked.find(params[:code], current_user, week: day, now: Time.current)
      flash[:left_notice] = leave.notice(left, shown: shown, already: already)
      redirect_to page_path
    end

    # The bank wants to approve the payment with the student: that page, which then finishes joining.
    def joined(result)
      return redirect_to(page_path) unless result.status == :needs_approval

      redirect_to class_payment_page_path(result.place.id, return_to: page_path)
    end

    # The coach hid the class from this login (GroupClasses::Hiding): the booking page says it is no
    # longer available, and nothing about why.
    def turn_away
      return unless GroupClasses::Hiding.hidden_from?(@group_class, current_user, now: Time.current)

      flash[:class_gone] = Copy.refusal("class_gone")
      redirect_to "/#{@group_class.coach_profile.slug}"
    end

    # @week: the class shown is another week than the one the link itself opens.
    def find_class
      now = Time.current
      @group_class = GroupClasses::Linked.find(params[:code], current_user, week: params[:week], now: now)
      return not_found unless @group_class

      find_week
    end

    def find_week
      series = @group_class.group_class_series
      @week = @group_class if series && @group_class != series.class_to_show(Time.current)
    end

    # A press about a place is about the class the page showed, whatever became of it since: never the next week. A page
    # from before its forms named the class is opened again, for the person to see which day it is.
    def find_shown_class
      shown = GroupClasses::Linked.shown(params[:code], text_param(:class_id))
      unless shown
        flash[:leave_error] = Copy.refusal("class_page_old")
        return redirect_to(page_path)
      end

      @group_class = shown
      find_week
    end

    # Said when ?week= names a week they have no place in (an email's link, once the place was given up), or one that was
    # cancelled, as the page then shows another class. Not after giving that place up just now, which is said already, nor
    # once the whole weekly class is cancelled: so is the one shown, and it says so.
    def other_week_line
      return if flash[:left_notice] || params[:week].blank? || !current_user || !@group_class.weekly? || @group_class.status == "cancelled"

      week = Date.iso8601(params[:week].to_s)
      shown = @group_class.starts_at.in_time_zone.to_date
      return if week == shown

      day = ->(date) { Copy.past_day(date, Time.current) }
      series = @group_class.group_class_series
      off = series.group_classes.exists?(starts_at: series.starts_at_on(week), status: "cancelled")
      "#{off ? "The class on #{day.(week)} is cancelled" : "You don't have a place on #{day.(week)}"}, so this page shows the class on #{day.(shown)}."
    rescue ArgumentError
      nil
    end

    # Where signing in comes back to: this class, in the week asked for. Not with what else the address had (a shared
    # link's own marks), which safe_return_path can refuse.
    def signed_in_path = [ request.path, params.permit(:week).to_query.presence ].compact.join("?")

    def page_path = @week ? GroupClasses::Page.week_path(@week) : "/g/#{@group_class.shared_code}"
  end
end
