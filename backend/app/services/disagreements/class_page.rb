module Disagreements
  # What one side sees of a disagreement about a student's place in a group class: a lesson's sentences (Page), about
  # that place alone. The coach has every student of the class on one screen, and a parent can have two children in it, so
  # they name the student.
  class ClassPage < Page
    # "Disagreement about Chloe's place", or "Disagreement" for the student's own.
    def title = own? ? TITLE : "#{TITLE} about #{student}'s place"
    def own? = @lesson.learner.user_id == @viewer.id
    def student = Copy.first_name(@lesson.learner.name)

    private

    def noun = "class"

    # "this class" for the student's own place, or "Chloe's place in this class".
    def about = own? ? "this class" : "#{student}'s place in this class"
    # An adult's own place: "Priya disagrees about this class.", not "about Priya's place".
    def about_from(person) = @lesson.learner.user_id == person.id ? "this class" : about

    # "so your place is charged in full.", or for one a paid month covers "so nothing comes back for Chloe's place."
    def charged_line
      went = GroupClasses::NoShowWords.new(@lesson.no_show_report).if_went_ahead(@viewer)
      went ? ", so #{went}." : ". There is nothing to pay for it."
    end

    def not_charged_yet? = @lesson.unpaid_charge.nil? && still_to_pay?

    # Until it is charged or, when the card said no, paid.
    def still_to_pay?
      return !@lesson.unpaid_charge.paid? if @lesson.unpaid_charge

      !@lesson.monthly && !nothing_to_pay? && @lesson.card_payments.none? { _1.status == "charged" }
    end

    def nothing_to_pay? = GroupClasses::Price.place_cents(@lesson).zero?
    def payer = @payer ||= (@lesson.month_payer if @lesson.monthly) || @lesson.payer
  end
end
