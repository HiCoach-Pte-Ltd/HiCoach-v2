module Emails
  # The emailed reminders about a student's place in a group class (Urgent says who gets them).
  class UrgentClass
    KINDS = %w[class_needs_approval class_place_lost class_unpaid].freeze

    def self.place(notification) = GroupClassPlace.find_by(id: notification.data["place_id"])

    def initialize(notification)
      @notification = notification
      @data = notification.data
      @place = self.class.place(notification)
      @class = @place.group_class
    end

    def message
      case @notification.kind
      when "class_needs_approval" then needs_approval
      when "class_place_lost" then place_lost
      when "class_unpaid" then unpaid
      end
    end

    private

    def day = Copy.day(@class.starts_at)
    def day_time = Copy.day_time(@class.starts_at)
    def coach = Copy.first_name(@class.coach_profile.user.name)
    def title = "#{@class.shown_title} with #{coach}"

    # "your place", or "Chloe's place" for a parent.
    def whose
      learner = @place.learner
      learner.user_id == @notification.user_id ? "your" : "#{Copy.first_name(learner.name)}'s"
    end

    def needs_approval
      by = Time.zone.parse(@data.fetch("approve_by"))
      Urgent::Message.new(subject: "Approve the payment for #{whose} class on #{day}",
                          lines: [ "Your bank wants to approve the payment for #{whose} place in #{title} on #{day_time}.",
                                   "Approve it by #{Copy.day_time(by)}, or the place is given up." ],
                          button: "Approve the payment", url: WebAddress.url("account/pay/class/#{@place.id}"))
    end

    def place_lost
      lines = [ "We couldn't hold the payment for #{whose} place in #{title} on #{day_time}, so the place is given up. " \
                "Nothing was charged." ]
      lines << "It was the third time, so the later weeks are given up too." if @data["weekly_ended"]
      lines << "Check your card, then join again if there is still space."
      Urgent::Message.new(subject: "#{whose.upcase_first} place in the class on #{day} is given up", lines: lines,
                          button: "Check your card", url: WebAddress.url("account/card?return_to=/g/#{@class.shared_code}"))
    end

    def unpaid
      Urgent::Message.new(subject: "#{whose.upcase_first} class on #{day} isn't paid for yet",
                          lines: [ "#{Copy.money(@data.fetch('amount_cents'))} for #{whose} place in #{title} on #{day_time} isn't paid for yet.",
                                   "You can't book another lesson or join a class until it's paid." ],
                          button: "Pay now", url: WebAddress.url("account/card"))
    end
  end
end
