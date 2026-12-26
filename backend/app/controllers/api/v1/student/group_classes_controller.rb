module Api
  module V1
    module Student
      # A group class's page, joining it or its waiting list, giving up a place and leaving the waiting list (spec,
      # "Group classes"): the same services and sentences as hicoach.app's /g/CODE. The id is the one a card of kind
      # group_class carries, for a class the family is in; or a class link's code, which opens the class for whoever
      # has the link, as hicoach.app does (week: another week of a weekly class the family has a place in). Adding a
      # card, paying what is owed and the bank's approval carry web_url, hicoach.app's page for it, which the app opens
      # as its own screen (piece A5).
      class GroupClassesController < StudentController
        # About a place the family has, or had: the class is the one its id names.
        GIVES_UP = %w[leave stop_waiting wait_way].freeze

        before_action :find_class

        # GET /api/v1/student/group_classes/:id {week}
        def show
          ::GroupClasses::GivePlaces.page_opened(@group_class, current_user)
          # A student in the class opening it after it was cancelled is when they saw it (LessonEvent).
          LessonEvent.seen!(@group_class, current_user) if @group_class.places.exists?(payer: current_user)
          render json: screen
        end

        # POST /api/v1/student/group_classes/:id/join {myself, child_names: [], child_birth_years: [], one_week: [], one_week_class, shown, shown_card}: as hicoach.app's
        # join (Web::GroupClassesController#join), paying for each class. Sent again (a double tap, or an answer lost),
        # nobody is in it twice, so it answers as the first time did: nothing more is held and the coach isn't told again.
        def join
          result = ::GroupClasses::Join.new(class_to_join, current_user, now: Time.current, myself: params[:myself],
                                            child_names: params[:child_names], child_birth_years: params[:child_birth_years],
                                            one_week: params[:one_week], one_week_class: params[:one_week_class], shown: text_param(:shown), shown_card: text_param(:shown_card)).call
          return answer(nil) unless result.status == :needs_approval

          approval_url = WebAddress.url("account/pay/class/#{result.place.id}?#{{ return_to: page_path }.to_query}")
          render json: { error: { code: "card_needs_approval", message: Copy.refusal("package_needs_approval"), web_url: approval_url } },
                 status: :conflict
        rescue ::Requests::Refused => e
          refused(e)
        end

        # POST /api/v1/student/group_classes/:id/wait {way, myself, child_names: [], child_birth_years: [], one_week_class, shown, shown_card}:
        # as hicoach.app's wait, way "automatic" or "tell", and what is open already is given at once, or told of. Sent
        # again for those in line already, or given their place from it, it answers the same.
        def wait
          now = Time.current
          joining = ::GroupClasses::JoinWaitingList.new(class_to_join, current_user, way: params[:way].to_s, now: now, myself: params[:myself],
                                                        child_names: params[:child_names], child_birth_years: params[:child_birth_years],
                                                        one_week_class: text_param(:one_week_class), shown: text_param(:shown), shown_card: text_param(:shown_card))
          joining.call
          ::GroupClasses::GivePlaces.new(class_to_join, now: now).call
          answer(nil)
        rescue ::Requests::Refused => e
          e.code == "class_in_line" && joining.in_line_already? ? answer(nil) : refused(e)
        end

        # POST /api/v1/student/group_classes/:id/leave {learner_id, scope}: scope this_class, or every_week for a
        # weekly class. Sent again for a place the family gave up already (a double tap, or an answer lost on a bad
        # connection), it answers as the first time did: nothing more is charged and the coach isn't told again.
        def leave
          leave = ::GroupClasses::Leave.new(@group_class, current_user, learner_id: params[:learner_id], scope: params[:scope],
                                                                         shown_cost: text_param(:shown_cost), now: Time.current)
          answer(left_notice(leave, leave.call))
        rescue ::Requests::Refused => e
          left = leave.given_up
          left ? answer(left_notice(leave, left)) : render_error(e.http_status, e.code, e.message)
        end

        # POST /api/v1/student/group_classes/:id/wait_way {learner_id, way, shown}: someone in line changes to the other way,
        # as hicoach.app's wait_way. Sent again, nothing changes and it answers the same; so it does once
        # "automatic" has given them the place.
        def wait_way
          now = Time.current
          way = params[:way].to_s
          ::GroupClasses::WaitingList.change_way(@group_class, current_user, params[:learner_id], way: way, now: now, shown: text_param(:shown))
          ::GroupClasses::GivePlaces.new(@group_class, now: now).call
          answer(way_notice(way))
        rescue ::Requests::Refused => e
          given = e.code == "class_not_in_line" && way == "automatic" && ::GroupClasses::WaitingList.given?(@group_class, current_user, params[:learner_id])
          given ? answer(way_notice(way)) : refused(e)
        end

        # POST /api/v1/student/group_classes/:id/stop_waiting {learner_id}. Sent again, it answers as the first time.
        def stop_waiting
          learner_id = params[:learner_id]
          if ::GroupClasses::WaitingList.leave(@group_class, current_user, learner_id, now: Time.current) ||
             ::GroupClasses::WaitingList.left?(@group_class, current_user, learner_id)
            return answer(::GroupClasses::WaitingList::LEFT_NOTICE)
          end

          render_error(:conflict, "class_not_in_line", Copy.refusal("class_not_in_line"))
        end

        private

        def way_notice(way) = ::GroupClasses::WaitingList.way_notice(@group_class, way, current_user, params[:learner_id], now: Time.current)

        # A login whose family only had a place or a place in line may send leave and stop_waiting again. A class its
        # coach hid from this login says only that it is no longer available, as its link does on hicoach.app.
        def find_class
          now = Time.current
          @group_class = ::Student::App::ClassScreen.find(current_user, params[:id], now: now, had: GIVES_UP.include?(action_name))
          return if @group_class
          # A weekly class's code opens whichever week is next, so giving something up takes that week's own id.
          return render_error(:conflict, "class_page_old", Copy.refusal("class_page_old")) if GIVES_UP.include?(action_name) && GroupClassSeries.find_by_code(params[:id])

          @group_class = ::GroupClasses::Linked.find(params[:id], current_user, week: params[:week], now: now)
          # A notice, or a screen left open, for a class whose place was given up since.
          return not_found(action_name == "show" && place_gone?(now) ? "class_place_gone" : "class_not_yours") unless @group_class

          not_found("class_gone") if ::GroupClasses::Hiding.hidden_from?(@group_class, current_user, now: now)
        end

        def place_gone?(now) = !::Student::App::ClassScreen.find(current_user, params[:id], now: now, had: true).nil?

        # The class hicoach.app's page for this id joins (Web::GroupClassesController#find_class): a weekly class's next
        # class, or another week of it the family has a place in, whose page is its ?week= one.
        def class_to_join = @class_to_join ||= week? || !series ? @group_class : series.class_to_show(Time.current)
        def series = @group_class.group_class_series
        def page_path = week? ? ::GroupClasses::Page.week_path(@group_class) : "/g/#{@group_class.shared_code}"

        def week?
          return @week if defined?(@week)

          @week = !series.nil? && @group_class != series.class_to_show(Time.current) && @group_class.status == "open" &&
                  Family.places(current_user).confirmed.exists?(group_class: @group_class)
        end

        # The service's own sentence. A card to add or change, or a lesson to pay for first, carries hicoach.app's card page as
        # web_url (the app's "Your card"), which comes back to the class's page.
        def refused(error)
          web_url = WebAddress.url("account/card?#{{ return_to: page_path }.to_query}") if %w[card_needed card_declined payment_owed].include?(error.code)
          render json: { error: { code: error.code, message: error.message, web_url: web_url }.compact }, status: error.http_status
        end

        def screen = ::Student::App::ClassScreen.new(@group_class.reload, current_user, now: Time.current).call

        def left_notice(leave, left) = leave.notice(left, shown: (@group_class if readable?))

        def readable? = ::Student::App::ClassScreen.readable?(@group_class, current_user)

        # The page as it now reads, or null once nothing lets this login read it.
        def answer(notice) = render(json: { notice: notice, group_class: (screen if readable?) })
      end
    end
  end
end
