module Admin
  # Giving a lesson's money back after the time to report a problem is over, HiCoach paying (Disagreements::LateGiveBack).
  # The form is on the lesson's page.
  class LessonGiveBacksController < BaseController
    # POST /lessons/:lesson_id/give_back {minutes, words}
    def create
      lesson = Lesson.find(params[:lesson_id])
      given = Disagreements::LateGiveBack.new(lesson, minutes: params[:minutes].to_i, words: text_param(:words), by: current_staff, now: Time.current).call
      redirect_to admin_lesson_path(lesson), notice: "#{Copy.money(given.refunded_cents)} goes back to the card, and HiCoach pays it. Both sides are told."
    rescue Refused => e
      redirect_to admin_lesson_path(lesson), alert: e.message
    rescue Payments::Unavailable
      redirect_to admin_lesson_path(lesson), alert: "Airwallex can't be reached just now, so nothing is given back yet. Try again in a few minutes."
    end
  end
end
