module Weather
  # A student asked before a class to cancel it for the weather, and the coach never answered. The class may have been
  # played in full, so silence isn't a yes here: HiCoach's staff ask the coach and mark what the coach says
  # (Decided, Joshua, M130). Until then nobody in the class is charged (GroupClasses::Settle), and the coach can still
  # answer in the app.
  module AskTheCoach
    # The reports staff are to ask about, the oldest class first.
    def self.to_ask(now)
      StudentWeatherReport.answerable.where(stopped_at: nil, group_classes: { ends_at: ..now - StudentWeatherReport::ANSWER_HOURS.hours })
                          .preload(:reported_by, group_class_place: { group_class: { coach_profile: :user } }).order("group_classes.ends_at")
    end

    # rained: whether the coach says that the weather stopped the class before it began. Then nobody pays; else everybody
    # pays as usual. Raises Admin::Refused.
    def self.answer(place, rained:, by:, now:)
      raise Admin::Refused, "Only staff named to approve payouts can mark it." unless StaffMember.approves_payouts?(by)
      raise Admin::Refused, "That report was answered in the meantime." unless to_ask(now).exists?(group_class_place_id: place.id)

      AnswerStudentReport.new(place, agree: rained, now: now, by: by).call
    rescue Requests::Refused
      raise Admin::Refused, "That report was answered in the meantime."
    end
  end
end
