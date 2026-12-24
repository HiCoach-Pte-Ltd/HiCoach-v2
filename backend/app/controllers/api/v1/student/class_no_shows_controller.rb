module Api
  module V1
    module Student
      # Reporting that the coach didn't show up for one learner's place in a group class, in the app: the services and
      # sentences of hicoach.app/home/classes/<place id>/no-show (Web::ClassNoShowsController), by the class's id and
      # learner_id. Whoever can change the place can (Family); anyone else's, and one given up, is "not found". One
      # that can't be reported now is refused (not_reportable); a report that no longer waits can't be taken back
      # (not_waiting).
      class ClassNoShowsController < StudentController
        before_action :find_place
        rescue_from(::Requests::Refused) { |e| render_error(e.http_status, e.code, e.message) }

        # GET /api/v1/student/group_classes/:id/no_show {learner_id}
        def show
          ::Student::ClassNoShowPage.check_open!(@place, now: Time.current)
          render json: ::Student::App::ClassNoShowScreen.new(@place, current_user, now: Time.current).call
        end

        # POST /api/v1/student/group_classes/:id/no_show {learner_id}
        def create
          once(done: -> { sent_again.no_show?(@place) }) { ::NoShows::Report.new(current_user, @place, now: Time.current).call }
          done ::Student::ClassNoShowPage.done_notice(@place)
        end

        # POST /api/v1/student/group_classes/:id/no_show/take_back {learner_id}
        def take_back
          ::NoShows::TakeBack.new(@place, by: current_user, now: Time.current).call
          done ::Student::ClassNoShowPage::TAKEN_BACK_NOTICE
        end

        private

        def done(notice)
          group_class = GroupClass.find(@place.group_class_id)
          render json: { notice: notice, group_class: ::Student::App::ClassScreen.new(group_class, current_user, now: Time.current).call }
        end

        def find_place
          @place = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user })
                         .find_by(group_class_id: params[:id], learner_id: params[:learner_id])
          not_found("class_not_yours") unless @place
        end
      end
    end
  end
end
