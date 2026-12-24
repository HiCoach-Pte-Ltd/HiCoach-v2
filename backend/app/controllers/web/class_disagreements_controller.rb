module Web
  # The student, or a parent, disagrees about one place in a group class, once its report that the coach didn't show up is
  # answered, or answers the coach who does: a lesson's pages and rules (DisagreementsController). Whoever can change the
  # place can (Family); anyone else's place, and one given up, is "not found".
  class ClassDisagreementsController < DisagreementsController
    private

    def find_lesson
      return go_sign_in unless current_user

      @lesson = Family.places(current_user).confirmed.includes(:learner, group_class: { coach_profile: :user }).find_by(id: params[:id])
      not_found unless @lesson
    end

    # The class's own page. Before the place is found (someone who still has to add their number), the way back here.
    def return_path = @lesson ? ::Student::ClassNoShowPage.class_path(@lesson) : disagree_path
    def disagree_path = "/home/classes/#{params[:id]}/disagree"
  end
end
