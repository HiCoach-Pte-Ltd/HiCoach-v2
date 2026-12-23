module LessonLinks
  # Whoever's card was charged early for a lesson link (Payments::TakenEarly) is told when that money becomes credit
  # because the lesson isn't theirs: the link ran out, was taken back or lost its time, someone else is accepting it, or the
  # coach's account was switched off (spec, "Money taken early"). Not when they did it themselves, as the page they are on
  # says it, nor when the notice they get of the lesson says it, nor while their own account is off.
  module MoneyBack
    KIND = "link_money_back".freeze

    # The money that waits for these lessons, read before they close.
    def self.waiting(lessons) = CardPayment.where(lesson: lessons, status: "held").where.not(taken_early_at: nil).to_a

    # payments: any that waited or were let go; only those that are credit now are told of.
    def self.tell(payments)
      payments.each do |payment|
        next if payment.reload.status != "credited" || Identity::Access.refused?(payment.payer)

        lesson = payment.lesson
        Notify.record(user: payment.payer, kind: KIND, lesson: lesson,
                      data: { starts_at: lesson.starts_at.in_time_zone.iso8601, weekly: lesson.recurring_series_id.present? && lesson.lesson_link.nil?,
                              line: Payments::TakenEarly.came_back_line(payment) })
      end
    end
  end
end
