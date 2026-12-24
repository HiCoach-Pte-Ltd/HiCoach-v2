# The records on the panel's Timed work page, named and linked to where staff see them.
module AdminTimedWorkHelper
  # A no-break space keeps "am" or "pm" beside its hour where a narrow column wraps the time.
  def timed_work_time(time) = sg_time(time)&.sub(/ (?=[ap]m\z)/, "\u00a0")

  def timed_work_record(record)
    case record
    when Lesson then link_to "Lesson on #{sg_time(record.starts_at)}, #{record.learner.name} with #{record.coach_profile.user.name}", admin_lesson_path(record)
    when GroupClass then link_to "#{record.shown_title} on #{sg_time(record.starts_at)}, by #{record.coach_profile.user.name}", admin_group_class_path(record)
    when GroupClassPlace then safe_join([ "#{record.learner.name}'s place: ", timed_work_record(record.group_class) ])
    when CardPayment then safe_join([ "Hold of #{Copy.money(record.amount_cents)}: ", timed_work_record(record.subject) ])
    when CardRefund then safe_join([ "Refund of #{Copy.money(record.amount_cents)}: ", timed_work_record(record.card_payment&.subject || record.paid) ])
    when ClassMonth then safe_join([ "#{record.name} of #{record.group_class_series.shown_title}, paid by ", person_link(record.payer) ])
    when PackagePurchase then safe_join([ "#{record.title}, bought by ", person_link(record.payer), " from ", person_link(record.coach_profile.user) ])
    when Payout then safe_join([ "Payout of #{Copy.money(record.amount_cents)} to ", person_link(record.withdrawal.coach_profile.user) ])
    when CardDispute then safe_join([ link_to("Dispute #{record.airwallex_id}", admin_disputes_path), " of ", person_link(record.payer), "'s payment to ", person_link(record.coach_profile.user) ])
    when CoachProfile then person_link(record.user)
    when User then person_link(record)
    end
  end
end
