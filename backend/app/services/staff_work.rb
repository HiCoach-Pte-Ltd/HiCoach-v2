# Emails to staff about work that waits for them in the panel (Q40), to the same address as ReportAlert's. Only counts, dates
# and links: no name and no amount. Money that is stuck at Airwallex is told by StuckMoneyJob, and is none of these.
module StaffWork
  # Every 15 minutes: a bank's dispute with a day to answer by, once at each stage: the bank can ask again at the next one,
  # with a new day. Everything else waits for the morning, so that emails stay few.
  def self.tell_new
    return unless on?

    CardDispute.needing_answer.where.not(respond_by: nil).group_by(&:stage).each do |stage, disputes|
      untold = JobRun.untold("dispute_#{stage}", disputes)
      next if untold.empty?

      send_email("HiCoach: a bank needs an answer", [ [ disputes_said(untold), :admin_disputes_path ] ])
      JobRun.told!("dispute_#{stage}", untold)
    end
  end

  # Every morning, while there is any. A dispute whose day has passed is the bank's to decide, so it isn't counted here,
  # though it stays in the menu's number.
  def self.tell_waiting(now)
    return unless on?

    disputes = CardDispute.needing_answer.reject { _1.respond_by&.<= now }
    to_record = CardDispute.refund_waiting.size
    disagreements = Disagreement.undecided.count
    to_ask = Weather::AskTheCoach.to_ask(now).count
    due, refunds = CardRefund.waiting_for_staff.partition(&:due_after_bank?).map(&:size)
    payouts, unpaid = to_approve(now), unpaid_count
    ids = Coach::IdPictures.waiting_count
    lines = [
      ([ disputes_said(disputes), :admin_disputes_path ] if disputes.any?),
      ([ said(to_record, "refund of a bank's enquiry waits to be recorded", "refunds of banks' enquiries wait to be recorded"), :admin_disputes_path ] if to_record.positive?),
      ([ said(disagreements, "disagreement about a lesson waits", "disagreements about lessons wait"), :admin_disagreements_path ] if disagreements.positive?),
      ([ said(due, "card refund can be sent now: the bank has finished", "card refunds can be sent now: the bank has finished"), :admin_disagreements_path ] if due.positive?),
      ([ said(refunds, "card refund didn't go through", "card refunds didn't go through"), :admin_disagreements_path ] if refunds.positive?),
      ([ said(to_ask, "student asked to cancel a class for the weather, and the coach never answered: ask the coach",
              "students asked to cancel a class for the weather, and the coach never answered: ask the coach"), :admin_disagreements_path ] if to_ask.positive?),
      ([ said(ids, "coach's ID waits to be checked", "coaches' IDs wait to be checked"), :admin_payouts_path ] if ids.positive?),
      ([ said(payouts, "payout waits to be approved", "payouts wait to be approved"), :admin_payouts_path ] if payouts.positive?),
      ([ said(unpaid, "case is on Unpaid", "cases are on Unpaid"), :admin_unpaid_lessons_path ] if unpaid.positive?)
    ].compact
    send_email("HiCoach: work is waiting", lines, day: now.to_date) if lines.any?
  end

  # Without those to a bank account that was just changed, or that wait for the coach's ID: nobody can approve one before.
  def self.to_approve(now) = Payouts::List.new(now: now).due.count { !_1.bank_account&.waits?(now) && !_1.id_waits }

  # The numbers beside "Disputes", "Disagreements" and "Unpaid" in the menu. Each counts what its page asks staff to do, and
  # so does the morning's email.
  def self.disputes_count = CardDispute.needing_answer.count + CardDispute.refund_waiting.size

  def self.disagreements_count
    Disagreement.undecided.count + CardRefund.waiting_for_staff.count + Weather::AskTheCoach.to_ask(Time.current).count
  end

  def self.unpaid_count
    UnpaidCharge.owing.count + LeftOverPayment.open.count + Lesson.old_app_to_give_back.count +
      GroupClasses::WasHeld.to_ask(Time.current).size
  end

  def self.on? = ReportAlert.to && Emails.on?

  def self.send_email(subject, lines, day: nil)
    links = lines.map { |line, path| [ line, ReportAlert.link(path) ] }
    ReportMailer.waiting(ReportAlert.to, links, subject: subject, day: day).deliver_later
  end

  def self.disputes_said(disputes)
    first = disputes.filter_map(&:respond_by).min
    said(disputes.size, "bank dispute needs HiCoach's answer", "bank disputes need HiCoach's answer") +
      (first ? ". The #{"earliest " if disputes.many?}date to answer by is #{Copy.day_time(first)}" : "")
  end

  def self.said(count, one, many) = "#{count} #{count == 1 ? one : many}"
  private_class_method :on?, :to_approve, :send_email, :disputes_said, :said
end
