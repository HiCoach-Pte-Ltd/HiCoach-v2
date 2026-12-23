# Emails to staff about work that waits for them in the panel (Q40), to the same address as ReportAlert's. Only counts, dates
# and links: no name and no amount. Money that is stuck at Airwallex is told by StuckMoneyJob, and is none of these.
module StaffWork
  # Every 15 minutes, each once: a disagreement, which holds back the coach's pay, and a bank's dispute with a day to answer by.
  def self.tell_new
    return unless on?

    tell("disagreement", Disagreement.undecided.to_a) do |rows|
      [ "HiCoach: a disagreement is waiting", said(rows.size, "disagreement about a lesson waits", "disagreements about lessons wait"), :admin_disagreements_path ]
    end
    # By stage: the bank can ask again at the next one, with a new day.
    CardDispute.needing_answer.where.not(respond_by: nil).group_by(&:stage).each do |stage, disputes|
      tell("dispute_#{stage}", disputes) { |rows| [ "HiCoach: a bank needs an answer", disputes_said(rows), :admin_disputes_path ] }
    end
  end

  # Every morning, while there is any.
  def self.tell_waiting(now)
    return unless on?

    disputes = CardDispute.needing_answer.to_a
    refunds, payouts, unpaid = CardRefund.waiting_for_staff.count, Payouts::List.due_count(now), unpaid_count
    lines = [
      ([ disputes_said(disputes), :admin_disputes_path ] if disputes.any?),
      ([ said(refunds, "card refund didn't go through", "card refunds didn't go through"), :admin_disagreements_path ] if refunds.positive?),
      ([ said(payouts, "payout waits to be approved", "payouts wait to be approved"), :admin_payouts_path ] if payouts.positive?),
      ([ said(unpaid, "case is on Unpaid", "cases are on Unpaid"), :admin_unpaid_lessons_path ] if unpaid.positive?)
    ].compact
    send_email("HiCoach: work is waiting", lines) if lines.any?
  end

  # The number beside "Unpaid" in the menu.
  def self.unpaid_count
    UnpaidCharge.owing.count + LeftOverPayment.open.count + Lesson.old_app_to_give_back.where("cancellations.cancelled_at > ?", 14.days.ago).count
  end

  def self.on? = ReportAlert.to && Emails.on?

  def self.tell(what, records)
    untold = JobRun.untold(what, records)
    return if untold.empty?

    subject, *line = yield(untold)
    send_email(subject, [ line ])
    JobRun.told!(what, untold)
  end

  def self.send_email(subject, lines)
    links = lines.map { |line, path| [ line, ReportAlert.link(path) ] }
    ReportMailer.waiting(ReportAlert.to, links, subject: subject).deliver_later
  end

  def self.disputes_said(disputes)
    first = disputes.filter_map(&:respond_by).min
    said(disputes.size, "bank dispute needs HiCoach's answer", "bank disputes need HiCoach's answer") +
      (first ? ". The #{"earliest " if disputes.many?}date to answer by is #{Copy.day_time(first)}" : "")
  end

  def self.said(count, one, many) = "#{count} #{count == 1 ? one : many}"
  private_class_method :on?, :tell, :send_email, :disputes_said, :said
end
