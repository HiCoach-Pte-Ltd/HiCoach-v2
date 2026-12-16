module Api
  module V1
    module Student
      # A group class's page, giving up a place, and leaving its waiting list or changing how they wait on it
      # (spec, "Group classes"): the same services and sentences as hicoach.app's /g/CODE. The id is the one a
      # card of kind group_class carries. Joining, joining the waiting list, taking a place from it, "Bring a
      # friend" and the bank's approval stay on hicoach.app (web_url) for now: they need a card, which the app's
      # piece A5 brings.
      class GroupClassesController < StudentController
        before_action :find_class

        # GET /api/v1/student/group_classes/:id
        def show
          # A student in the class opening it after it was cancelled is when they saw it (LessonEvent).
          LessonEvent.seen!(@group_class, current_user) if @group_class.places.exists?(payer: current_user)
          render json: screen
        end

        # POST /api/v1/student/group_classes/:id/leave {learner_id, scope}: scope this_class, or every_week for a
        # weekly class. Sent again for a place the family gave up already (a double tap, or an answer lost on a bad
        # connection), it answers as the first time did: nothing more is charged and the coach isn't told again.
        def leave
          leave = ::GroupClasses::Leave.new(@group_class, current_user, learner_id: params[:learner_id], scope: params[:scope], now: Time.current)
          answer(leave.notice(leave.call))
        rescue ::Requests::Refused => e
          left = leave.given_up
          left ? answer(leave.notice(left)) : render_error(e.http_status, e.code, e.message)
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

        # POST /api/v1/student/group_classes/:id/waiting_way {learner_id, way}: one of theirs in line changes how
        # they wait, way "automatic" (Join automatically) or "tell_me" (Tell me when there's a place). Someone who
        # now joins automatically has a place that is open at once, and is told so. Sent again, it answers as the
        # first time.
        def waiting_way
          now = Time.current
          wait = ::GroupClasses::WaitingList.switch(@group_class, current_user, params[:learner_id], params[:way], now: now)
          ::GroupClasses::GivePlaces.new(@group_class, now: now).call
          answer(::GroupClasses::WaitingList.way_notice(wait.reload, current_user))
        rescue ::Requests::Refused => e
          render_error(e.http_status, e.code, e.message)
        end

        private

        # A login whose family only had a place or a place in line may send leave and stop_waiting again.
        def find_class
          @group_class = ::Student::App::ClassScreen.find(current_user, params[:id], now: Time.current, had: action_name != "show")
          not_found unless @group_class
        end

        def screen = ::Student::App::ClassScreen.new(@group_class.reload, current_user, now: Time.current).call

        # The page as it now reads, or null once nothing lets this login read it.
        def answer(notice)
          readable = ::Student::App::ClassScreen.readable?(@group_class, current_user)
          render json: { notice: notice, group_class: (screen if readable) }
        end
      end
    end
  end
end
