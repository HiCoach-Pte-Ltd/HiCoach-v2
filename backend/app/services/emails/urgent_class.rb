module Emails
  # The emailed reminders about a student's place in a group class (Urgent says who gets them).
  class UrgentClass
    KINDS = %w[class_needs_approval class_place_lost class_unpaid class_place_given class_place_missed
               class_place_open class_terms_changed class_every_week_open class_month_unpaid class_month_lost].freeze

    # The place it is about, or the month of a weekly class (ClassMonth); or the place in line, for
    # someone the waiting list passed over or told of a place; or that they come every week. Each names who learns and pays.
    def self.place(notification)
      data = notification.data
      return ClassMonth.find_by(id: data["class_month_id"]) if data["class_month_id"]

      GroupClassPlace.find_by(id: data["place_id"]) || GroupClassWait.find_by(id: data["wait_id"]) || GroupClassMember.find_by(id: data["member_id"])
    end

    # Urgent.settled? for these: place is a GroupClassPlace, a ClassMonth or, for a place that is free, the place in line.
    def self.settled?(notification, now)
      place = place(notification)
      case notification.kind
      when "class_needs_approval" then !needs_money?(place, now)
      when "class_place_given" then !in_class?(place, now)
      when "class_unpaid" then place&.unpaid_charge&.paid? || false
      when "class_month_unpaid" then !place&.open?
      when "class_place_open"
        place&.status != "waiting" || !to_come?(place.group_class, now) || place.group_class.joined >= place.group_class.capacity
      when "class_place_missed"
        group_class = GroupClass.find(notification.data.fetch("group_class_id"))
        !to_come?(group_class, now) || group_class.places.confirmed.exists?(learner_id: place&.learner_id)
      when "class_terms_changed" then change_off?(notification)
      when "class_every_week_open" then place.nil? || GroupClasses::WaitingList.spaces_every_week(place.group_class.group_class_series) < 1
      else false
      end
    end

    def self.in_class?(place, now) = place&.status == "confirmed" && to_come?(place.group_class, now)
    # A place they have, with no money held or taken for it.
    def self.needs_money?(place, now) = in_class?(place, now) && !place.card_payments.exists?(status: %w[held charged])
    def self.to_come?(group_class, now) = group_class.status == "open" && group_class.starts_at > now

    # The change it tells of was called off or planned anew since, and a later notice said so ("The change from Wed 3 Feb we
    # told you about is off."). Read last, this one would be believed.
    def self.change_off?(notification)
      return false unless notification.data["next_on"]

      weeks = GroupClass.where(group_class_series_id: GroupClass.where(id: notification.data["group_class_id"]).select(:group_class_series_id)).ids
      Notification.where(user_id: notification.user_id, kind: notification.kind).where("created_at > ?", notification.created_at)
                  .any? { weeks.include?(_1.data["group_class_id"]) && _1.data["lines"].first.end_with?(GroupClasses::ChangeTerms::IS_OFF) }
    end
    private_class_method :to_come?, :change_off?

    def initialize(notification)
      @notification = notification
      @data = notification.data
      @place = self.class.place(notification)
      @class = @place.is_a?(GroupClassPlace) ? @place.group_class : GroupClass.find(@data.fetch("group_class_id"))
    end

    def message
      case @notification.kind
      when "class_needs_approval" then needs_approval
      when "class_place_lost" then place_lost
      when "class_unpaid" then unpaid
      when "class_place_given" then place_given
      when "class_place_missed" then place_missed
      when "class_place_open" then place_open
      when "class_terms_changed" then terms_changed
      when "class_every_week_open" then every_week_open
      when "class_month_unpaid" then month_unpaid
      when "class_month_lost" then month_lost
      end
    end

    private

    def day = Copy.day(@class.starts_at)
    def day_time = Copy.day_time(@class.starts_at)
    def coach = Copy.first_name(@class.coach_profile.user.name)
    def title = "#{@class.shown_title} with #{coach}"

    # "your place", or "Chloe's place" for a parent.
    def whose
      @place.learner.user_id == @notification.user_id ? "your" : "#{learner_name}'s"
    end

    def learner_name = Family.first_name(@place.learner.name, @notification.user)

    def needs_approval
      by = Time.zone.parse(@data.fetch("approve_by"))
      Message.new(subject: "Approve the payment for #{whose} class on #{day}",
                  lines: [ "Your bank wants you to approve #{Copy.money(@data.fetch('amount_cents'))} for #{whose} place in #{title} on #{day_time}.",
                           "Approve it by #{Copy.day_time(by)}, or the place is given up." ],
                  button: "Approve the payment", url: WebAddress.url("account/pay/class/#{@place.id}"))
    end

    def started = whose == "your" ? "you started" : "#{learner_name} started"

    def place_lost
      # Money was taken, or may have been: then it isn't said that nothing was charged (GroupClasses::PlaceLost).
      goes_back = Payments::PlaceMoneyBack.line([ @place ], @place.payer)
      taken = @data["taken_cents"] unless goes_back
      not_the_card = @data["out_of_reach"] || @data["not_approved"] || @data["checking"] || @data["taken_settled"]
      money = if goes_back then goes_back
      elsif taken then "But #{Copy.money(taken)} was taken from your card for it. HiCoach is sorting it out."
      elsif @data["checking"] then CardPayment::STILL_CHECKING
      elsif !@data["taken_settled"] then "Nothing was charged#{", and nothing is wrong with your card" if @data["out_of_reach"]}."
      end
      place = "the payment for #{whose} place in #{title} on #{day_time}"
      why = if @data["approval_shut"] then "#{place.upcase_first} couldn't be approved while HiCoach was closed, so the place is given up."
      elsif @data["not_approved"] then "You didn't approve #{place} in time, so it's given up."
      elsif @data["out_of_reach"] then "HiCoach couldn't reach the bank to hold #{place}, so it's given up."
      else "We couldn't hold #{place}, so the place is given up."
      end
      lines = [ [ why, money ].compact.join(" ") ]
      third = "It was the third time#{" a payment couldn't be held" if not_the_card}"
      if @data["for_everyone"]
        lines << (@data["weekly_ended"] ? "#{third}, and #{started} it, so the entire series is cancelled for everyone." : "#{started.upcase_first} it, so the class is cancelled for everyone.")
      elsif @data["weekly_ended"]
        lines << "#{third}, so the later weeks are given up too."
      end
      lines << "#{whose == "your" ? "You keep" : "#{learner_name.upcase_first} keeps"} the other weeks." if @data["keeps_other_weeks"]
      again = if @data["for_everyone"] then ("Check your card before you book again." unless not_the_card)
      else not_the_card ? "You can join again if there is still space." : "Check your card, then join again if there is still space."
      end
      lines << again if again && !taken
      # Nothing is wrong with a card that money was taken from.
      button, path = not_the_card || taken ? [ "See the class", "g/#{@class.shared_code}" ] : [ "Check your card", "account/card?return_to=/g/#{@class.shared_code}" ]
      Message.new(subject: "#{whose.upcase_first} place in the class on #{day} is given up", lines: lines, button: button, url: WebAddress.url(path))
    end

    # From the waiting list: they are in the class without being asked again.
    def place_given
      every_week = @data["every_week"]
      runs = every_week ? "every #{@class.group_class_series.weekday_name} from #{day_time}" : "on #{day_time}"
      lines = [ "A place opened, so #{who_is} in #{title} #{runs}." ]
      if @data["amount_cents"]
        lines << "It's charged to your card like any class, when the class ends: #{Copy.money(@data['amount_cents'])} at most#{' each week' if every_week}."
      end
      lines << "If it doesn't suit any more, cancel it on the class's page.#{cancelling}"
      path = @class.weekly? && !every_week ? GroupClasses::Page.week_path(@class) : "/g/#{@class.shared_code}"
      Message.new(subject: "#{who_is.upcase_first} in the class on #{day}", lines: lines, button: "See the class",
                  url: WebAddress.url(path.delete_prefix("/")))
    end

    # "you're", or "Chloe is" for a parent.
    def who_is = whose == "your" ? "you're" : "#{learner_name} is"

    # As it is when the email is sent, which can be hours after they got the place.
    def cancelling
      return " That's free until #{Copy.day_time(free_until)}." if free_until >= Time.current

      " It's too late to cancel the class on #{day} for free, so you still pay for that one." if GroupClasses::LateCancel.late?(@place, now: Time.current)
    end

    # An hour from now when this email is the first they hear of it, else until when it is free already; or when free
    # cancellation ends if that is later.
    def free_until
      hour = @place.free_from_notice ? Time.current + GroupClasses::GivePlaces::FREE_FOR : @place.free_until || Time.zone.parse(@data.fetch("free_until"))
      [ hour, @class.cancellation_window_closes_at ].max
    end

    # Why they didn't get the place that opened, by the notice's reason.
    MISSED = {
      "declined" => "Your card was declined",
      "no_card" => "There's no card on your account that can be charged",
      "owed" => "You still have something to pay",
      "approval" => "Your bank wanted you to approve the payment, and the class was too close to wait for that"
    }.freeze

    def place_missed
      why = MISSED.fetch(@data.fetch("reason"))
      who = whose == "your" ? "You" : learner_name
      Message.new(subject: "#{who.upcase_first} didn't get the place in the class on #{day}",
                  lines: [ "A place opened in #{title} on #{day_time}. #{why}, so #{whose == "your" ? "you" : who} didn't get it. Nothing was charged.",
                           "#{who_is.upcase_first} off the waiting list now. Check your card, then join the class or its waiting list again." ],
                  button: "Check your card", url: WebAddress.url("account/card?return_to=/g/#{@class.shared_code}"))
    end

    # From the waiting list, to those who are only told: nothing is held, and the place is kept for nobody.
    def place_open
      Message.new(subject: "A place is free in the class on #{day}",
                  lines: [ "A place is free in #{title} on #{day_time}.",
                           "It isn't kept for you: the first to join the class gets it." ],
                  button: "See the class", url: WebAddress.url("g/#{@class.shared_code}"))
    end

    # A weekly class has another price or place from a date (GroupClasses::ChangeTerms).
    def terms_changed
      leave = [ "If that doesn't suit you, you can cancel the entire series on the class's page. Only a class you cancel after free cancellation has ended is still paid for." ] unless @data.fetch("lines").last.start_with?("Nothing changes")
      new = @data["called_off"] ? ": the change is off" : @data["next_on"] ? " changes" : " has changed"
      Message.new(subject: "#{title}#{new}", lines: [ *@data.fetch("lines"), *leave ],
                  button: "See the class", url: WebAddress.url("g/#{@class.shared_code}"))
    end

    # To someone who waited for one week of a weekly class and got none (GroupClasses::WaitedInVain).
    def every_week_open
      title = "#{@data.fetch('title')} with #{coach}"
      Message.new(subject: "A place is free in #{title}",
                  lines: [ "A place is free in #{title} every #{@class.group_class_series.weekday_name}, from #{day_time}.",
                           "It isn't kept for you: the first to join the class gets it." ],
                  button: "See the class", url: WebAddress.url("g/#{@class.shared_code}"))
    end

    # @place is the ClassMonth. It is said at once, on the 1st (spec, "Monthly subscriptions").
    def month_unpaid
      month = @place.name
      money = Copy.money(@data.fetch("amount_cents"))
      why = case @data["reason"]
      when "approval" then "Your bank wants you to approve #{money} for #{month}"
      when "no_card" then "There's no card on your account that can be charged #{money} for #{month}"
      else "Your card was declined, so #{money} for #{month} isn't paid"
      end
      Message.new(subject: "Pay for #{month} to keep #{whose} place in the class",
                  lines: [ "#{why}.",
                           "Pay it by #{Copy.day_time(Time.zone.parse(@data.fetch('pay_by')))}, or #{whose} place in #{title}, every " \
                           "#{@class.group_class_series.weekday_name}, is given up." ],
                  button: "Pay for #{month}", url: WebAddress.url("account/pay/month/#{@place.id}"))
    end

    def month_lost
      Message.new(subject: "#{whose.upcase_first} place in the weekly class is given up",
                  lines: [ "#{@place.name} wasn't paid for in time, so #{whose} place in #{title} is given up. Nothing was charged for #{@place.name}.",
                           "Check your card, then join again if there is still space." ],
                  button: "Check your card", url: WebAddress.url("account/card?return_to=/g/#{@class.shared_code}"))
    end

    def unpaid
      Message.new(subject: "#{whose.upcase_first} class on #{day} isn't paid for yet",
                  lines: [ "#{Copy.money(@data.fetch('amount_cents'))} for #{whose} place in #{title} on #{day_time} isn't paid yet.",
                           "You can't book another lesson or join a class until it's paid." ],
                  button: "Pay now", url: WebAddress.url("account/card"))
    end
  end
end
