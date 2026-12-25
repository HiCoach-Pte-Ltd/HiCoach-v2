module Student
  # Said before a lesson is moved to a time by when its card had to be there already (S618): the move goes through, and the
  # lesson is cancelled minutes later (Payments::TooLateToHold). So whoever pays reads what to put right first. The other
  # parent isn't told about their card, as on the lesson's page (LessonPage#add_card_line).
  module CardFirst
    # times: the new times (RescheduleRequest::OfferedTime). accepts: "you accept" or "Daniel accepts". Nil when none is that soon.
    def self.line(lesson, user, times, accepts:, now:)
      return if user.id != lesson.payer_id

      times = times.select { _1.starts_at > now }.sort_by(&:starts_at)
      # The lesson as it would be at one of them, never saved. The soonest says why, or the last: a lesson from the old app
      # goes ahead without a card at the sooner ones (CardGrace.paid_at_once?).
      moved = Lesson.find(lesson.id)
      at = ->(time) { moved.tap { _1.assign_attributes(starts_at: time.starts_at, ends_at: time.ends_at) } }
      soon = times.select { Payments::PlaceHold.deadline(at.(_1)) <= now }
      return if soon.empty?

      why = [ soon.first, soon.last ].uniq.lazy.filter_map { Payments::TooLateToHold.why(at.(_1), now: now) }.first or return

      which = if times.one? then "The new time is"
      elsif soon.size == times.size then "These times are"
      else "A time up to #{Copy.day_time(soon.last.starts_at)} is"
      end
      afterwards, first = {
        no_card: [ "add a card", "You have no card that works: add one first, in Account, Your card." ],
        declined: [ "add another card", "Your card was declined: add another first, in Account, Your card." ],
        approval: [ "approve the payment", "Your bank still wants you to approve it: do that first." ]
      }.fetch(why)
      "#{which} too soon to #{afterwards} afterwards: once #{accepts}, the lesson is cancelled. #{first}"
    end
  end
end
