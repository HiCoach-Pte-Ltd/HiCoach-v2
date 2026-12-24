module Api
  module V1
    module Student
      # The same about one learner's place in a group class, once its report that the coach didn't show up is answered: the
      # services and sentences of hicoach.app/home/classes/<place id>/disagree, by the class's id and the place's. Whoever
      # can change the place can (Family); anyone else's, and one given up, is "not found".
      class ClassDisagreementsController < DisagreementsController
        private

        def done(notice)
          render json: ::Student::App::ClassDisagreementScreen.done(@lesson, current_user, notice: notice, now: @now)
        end

        def find_lesson
          @now = Time.current
          @lesson = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user })
                          .find_by(group_class_id: params[:id], id: params[:place_id])
          not_found unless @lesson
        end
      end
    end
  end
end
