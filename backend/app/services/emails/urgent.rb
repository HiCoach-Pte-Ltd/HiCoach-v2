module Emails
  # The reminders that are also emailed: the ones where a student loses the lesson, or can't book
  # again, if they don't act (decided 9 Dec 2026). Students use the website with no app installed,
  # and the website sends no push, so without the email they would not hear at all.
  #
  #   lesson_needs_approval  the bank wants to approve the payment, by a time
  #   lesson_hold_failed     the payment couldn't be held, so the lesson is cancelled
  #   lesson_hold_lost       the hold was lost close to the lesson, so the coach can call it off
  #   lesson_unpaid          the lesson went ahead and isn't paid for
  #   lesson_card_missing    no card saved, one that didn't move from the old app, or one declined after it: add one, or the lesson is
  #                          cancelled (Payments::CardGrace); emailed even when the push reached a phone
  #   card_stopped           HiCoach can't charge the saved card any more: add one, or what is booked is lost (UrgentCard)
  #   class_needs_approval, class_place_lost, class_unpaid   the same for a place in a group class
  #                          (UrgentClass)
  #   class_place_given, class_place_missed   a class's waiting list gave them a place, which they pay
  #                          for without being asked again, or passed them over
  #   class_place_open       a place is free in a class whose waiting list they asked to be told by
  #   class_terms_changed    a weekly class they come to changes its price or place
  #   class_every_week_open  a place is free every week in a weekly class they waited for one week of, and got none
  #   class_month_unpaid, class_month_lost   a month of a weekly class isn't paid, or the place went with it
  #   package_renewal_declined   a package's auto-renew didn't go through, so it is bought again by hand
  #   package_renewal_needs_approval   the bank wants the student to approve a package's renewal
  #   credit_ends_soon       credit moved from the old app expires soon (Credits::EndsSoon); no other credit (Decided, Joshua, Q88)
  #
  # Only the person paying is emailed, never the coach, and not someone who stopped reminder emails
  # with the link at the foot of one.
  #
  # Nor someone the push of the same notice reached (slice 8, piece 11; spec, "Slice 8's choices"): a
  # person with a phone that allows notifications gets the email only after the push has had its
  # PUSH_WAIT, and none if it reached a phone (Push.reached?). Someone with no such phone is emailed at
  # once, as before. This covers only the kinds above (KINDS, UrgentClass::KINDS, PACKAGE_KINDS, MovedCredit::KIND).
  # Price emails (Emails::PriceChange) still go to everyone, since they come "on top of the notice in the
  # app", and so do the sign-in code, password reset code and password changed emails (CodeMailer), which
  # are no notices.
  class Urgent
    KINDS = %w[lesson_needs_approval lesson_hold_failed lesson_hold_lost lesson_unpaid lesson_card_missing card_stopped].freeze
    # Emailed at once even to someone whose phone the push reaches: "Cards that don't transfer" asks
    # for a push and an email both (spec, "Slice 8's choices").
    BOTH = %w[lesson_card_missing].freeze
    PACKAGE_KINDS = %w[package_renewal_declined package_renewal_needs_approval].freeze

    # How long the email waits for the push. PushJob tries 4 times over about two minutes (a few seconds,
    # then about 18 and 83 seconds apart, each try up to 20 seconds), so its last answer is in by then.
    # shortcut: a fixed wait, not "once every phone's last try is in"; a push still queued at the end (a
    # backed-up queue, or the test site waking with both jobs due) means the email goes as well, never
    # that it is lost. Upgrade if people with the app get both often.
    PUSH_WAIT = 5.minutes

    # Queues the email for a notification that has just been recorded, when it is one of these.
    # A fault here never stops what recorded the notification.
    def self.send_for(notification)
      return unless wanted?(notification)

      # After the notification is saved for good: the mail is written, and the push sent, by another process.
      ActiveRecord.after_all_transactions_commit { queue(notification) }
    rescue StandardError => e
      Rails.logger.error("Reminder email for notification #{notification.id} not queued: #{e.class}: #{e.message}")
    end

    # Waits for the push when one goes to a phone (Push.send_for picks the same phones), else sends now.
    def self.queue(notification)
      if !BOTH.include?(notification.kind) && Push::Words.pushed?(notification.kind) && Push.phones(notification.user).exists?
        UrgentEmailJob.set(wait: PUSH_WAIT).perform_later(notification.id)
      else
        deliver(notification)
      end
    rescue StandardError => e
      Rails.logger.error("Reminder email for notification #{notification.id} not queued: #{e.class}: #{e.message}")
    end

    # UrgentEmailJob, PUSH_WAIT after the notice: no email when its push reached a phone, else the email.
    # The stop link is read again, as it may have been pressed meanwhile.
    def self.after_push(notification)
      return unless Emails.reminds?(notification.user)
      return deliver(notification) if BOTH.include?(notification.kind) || !Push.reached?(notification)

      Notification.where(id: notification.id, emailed_at: nil, email_skipped_at: nil).update_all(email_skipped_at: Time.current)
    end

    # Queues the email unless it is already sent or skipped. The email first and the note that it went after it,
    # so a crash between the two (the job queue is another database) sends it twice and never loses it (Joshua,
    # 21 Dec 2026). One that couldn't be queued at all is sent by Missed.
    def self.deliver(notification)
      waiting = Notification.where(id: notification.id, emailed_at: nil, email_skipped_at: nil)
      return unless waiting.exists?

      ReminderMailer.urgent(notification).deliver_later
      waiting.update_all(emailed_at: Time.current)
    end
    private_class_method :queue, :deliver

    def self.wanted?(notification)
      return package_wanted?(notification) if PACKAGE_KINDS.include?(notification.kind)
      return Emails.reminds?(notification.user) if notification.kind == Payments::CardStopped::KIND
      return MovedCredit.wanted?(notification) if notification.kind == MovedCredit::KIND

      about = notification.lesson || UrgentClass.place(notification)
      user = notification.user
      (KINDS + UrgentClass::KINDS).include?(notification.kind) && about.present? && user.id == about.payer_id &&
        Emails.reminds?(user)
    end

    # The student who bought the package, unless they stopped reminder emails.
    def self.package_wanted?(notification)
      purchase = PackagePurchase.find_by(id: notification.data["purchase_id"])
      purchase.present? && purchase.payer_id == notification.user_id && Emails.reminds?(notification.user)
    end

    # Whether what the email asks for is done, or can't be done any more: the payment was approved or paid, or the
    # lesson, place or month it is about is gone. An email that waited would then say something untrue. One that only
    # says what happened (a lesson cancelled, a place given up) stays true.
    def self.settled?(notification, now = Time.current)
      case notification.kind
      when "lesson_needs_approval", "lesson_hold_lost" then !needs_money?(notification.lesson, now)
      when "lesson_card_missing"
        asks = notification.data["lessons"] || [ { "id" => notification.lesson_id, "place_id" => notification.data["place_id"] } ]
        asks.none? { ask_open?(_1, now) }
      when "lesson_unpaid" then notification.lesson&.unpaid_charge&.paid? || false
      when Payments::CardStopped::KIND then UrgentCard.settled?(notification, now)
      when *UrgentClass::KINDS then UrgentClass.settled?(notification, now)
      when *PACKAGE_KINDS then bought_since?(notification)
      when MovedCredit::KIND then MovedCredit.none_left?(notification)
      else false
      end
    end

    # Booked, not over, with no money held or taken for it, and not paid for with credit got since.
    def self.needs_money?(lesson, now)
      lesson&.status == "confirmed" && lesson.ends_at > now && !lesson.card_payments.exists?(status: %w[held charged]) &&
        Lessons::Payment.new(lesson, now: now).card_cents.positive?
    end

    # Whether one lesson or place of a lesson_card_missing notice still needs its card.
    def self.ask_open?(ask, now) = needs_money?(Lesson.find_by(id: ask["id"]), now) || UrgentClass.needs_money?(GroupClassPlace.find_by(id: ask["place_id"]), now)

    # The same package was bought after the notice, as Home asks before it offers it again (Student::Home).
    def self.bought_since?(notification)
      ended = PackagePurchase.where(id: notification.data["purchase_id"])
      PackagePurchase.paid.where.not(id: ended).exists?(payer_id: notification.user_id, package_id: ended.select(:package_id),
                                                        paid_at: notification.created_at..)
    end
    private_class_method :bought_since?

    def self.message(notification)
      if PACKAGE_KINDS.include?(notification.kind)
        about = notification.kind == "package_renewal_declined" ? package_declined(notification.data) : package_approve(notification.data)
        owed = Student::CardPage.owed_before_buying(notification.user)
        return owed ? owed_first(about, owed, notification.data) : about
      end

      return UrgentCard.new(notification).message if notification.kind == Payments::CardStopped::KIND
      return MovedCredit.message(notification) if notification.kind == MovedCredit::KIND

      (UrgentClass::KINDS.include?(notification.kind) ? UrgentClass : self).new(notification).message
    end

    def self.package_declined(data)
      package = Copy.package_title(data.fetch("hours"), data.fetch("sport_name"))
      coach = Copy.first_name(data.fetch("coach_name"))
      Message.new(subject: "Your package with #{coach} didn't renew",
                  lines: [ "We couldn't take #{Copy.money(data.fetch('price_cents'))} from your card to renew your #{package} with #{coach}. " \
                           "Nothing was charged, and it won't renew by itself again.",
                           "You can buy it again with another card." ],
                  button: "Buy it again", url: data.fetch("link_url"))
    end

    def self.package_approve(data)
      package = Copy.package_title(data.fetch("hours"), data.fetch("sport_name"))
      coach = Copy.first_name(data.fetch("coach_name"))
      Message.new(subject: "Approve the payment to renew your package with #{coach}",
                  lines: [ "Your bank wants you to approve #{Copy.money(data.fetch('price_cents'))} to renew your #{package} with #{coach}. " \
                           "Nothing has been taken yet.",
                           "Open the package, pay, and approve it with your bank." ],
                  button: "Approve the payment", url: data.fetch("link_url"))
    end

    # The package's page takes no payment while they owe something, so the email leads to what is owed.
    def self.owed_first(message, owed, data)
      Message.new(subject: "Your package with #{Copy.first_name(data.fetch('coach_name'))} didn't renew", lines: [ message.lines.first, owed ],
                  button: Student::CardPage::OWED_BUTTON, url: WebAddress.url(Student::CardPage::WEB_PATH))
    end
    private_class_method :owed_first

    def initialize(notification)
      @notification = notification
      @lesson = notification.lesson
      @data = notification.data
    end

    def message
      case @notification.kind
      when "lesson_needs_approval" then needs_approval
      when "lesson_hold_failed" then hold_failed
      when "lesson_hold_lost" then hold_lost
      when "lesson_unpaid" then unpaid
      when "lesson_card_missing" then card_missing
      end
    end

    private

    def day = Copy.day(@lesson.starts_at)
    def day_time = Copy.day_time(@lesson.starts_at)
    def coach = Copy.first_name(@lesson.coach_profile.user.name)

    def whose = Emails.whose(@lesson.learner, @notification.user)

    def needs_approval
      by = @data["approve_by"] && Time.zone.parse(@data["approve_by"])
      what_then = if by then "Approve it by #{Copy.day_time(by)}, or the lesson is cancelled."
      elsif @data["coach_decides"] == "waiting" then "Approve it now: until it's held, #{coach} can call the lesson off."
      elsif @data["coach_decides"] then "#{coach} is still teaching it. Approve it now, or your card is tried again when the lesson ends."
      else "Approve it now, so it's paid for when it ends. The lesson goes ahead."
      end
      Message.new(subject: "Approve the payment for #{whose} lesson on #{day}",
                  lines: [ "Your bank wants you to approve #{Copy.money(@data.fetch('amount_cents'))} for #{whose} lesson with #{coach} on #{day_time}.",
                           what_then ],
                  button: "Approve the payment", url: WebAddress.url("account/pay/#{@lesson.id}"))
    end

    def hold_failed
      return out_of_reach if @data["out_of_reach"]
      return not_approved if @data["not_approved"]
      return still_checking if @data["checking"]

      # Not every failed hold is the card's fault. Or there is no card: someone moved from the old app never added one.
      why, again, button =
        if @data["card_failed"] then [ "Your card failed", "You can book it again with a new card.", "Add a new card" ]
        elsif @data["no_card"] then [ "You have no card saved", "Add a card, then book again.", "Add a card" ]
        else [ "We couldn't hold the payment", "Check your card, then book again.", "Check your card" ]
        end
      lines = [ "#{why}, so #{whose} lesson with #{coach} on #{day_time} is cancelled. Nothing was charged." ]
      lines << "It was the third time, so the weekly lessons have stopped too." if @data["series_ended"]
      lines << again
      lines << [ other_weeks, card_for_them ].join if other_weeks
      Message.new(subject: "#{whose.upcase_first} lesson on #{day} is cancelled", lines: lines,
                  button: button, url: WebAddress.url("account/card"))
    end

    # One week of a weekly lesson is lost, and nobody should think that all of them are. By the series' own day: this
    # lesson can have been moved off it.
    def other_weeks
      "The other #{Copy.weekday_plural(@lesson.recurring_series.weekday)} stay booked" if @data["other_weeks"]
    end

    # The end of that sentence, when it was the card: what those weeks need, unless credit pays for all of them.
    def card_for_them
      return "." unless @data["other_weeks"] == "card"

      if @data["card_failed"] then ". Add a new card so they can go ahead."
      elsif @data["no_card"] then ", and need a card too."
      else "."
      end
    end

    # The hold failed because Airwallex couldn't be reached, so nothing here sends them to their card.
    def out_of_reach
      not_the_card "HiCoach couldn't reach the bank to hold the payment for #{whose} lesson with #{coach} on #{day_time}, so it's cancelled. " \
                   "#{@data["checking"] ? CardPayment::STILL_CHECKING : "Nothing was charged, and nothing is wrong with your card."}"
    end

    # Airwallex couldn't say whether the bank had approved the payment, so the money may have been taken.
    def still_checking
      not_the_card "We couldn't hold the payment for #{whose} lesson with #{coach} on #{day_time}, so it's cancelled. #{CardPayment::STILL_CHECKING}"
    end

    # The bank asked them to approve the payment, and they hadn't by the deadline, or couldn't: staff had stopped the cards then.
    def not_approved
      if @data["approval_shut"]
        return not_the_card "The payment couldn't be approved while HiCoach was closed, so #{whose} lesson with #{coach} on #{day_time} is cancelled. Nothing was charged."
      end

      not_the_card "You didn't approve the payment in time, so #{whose} lesson with #{coach} on #{day_time} is cancelled. Nothing was charged."
    end

    def not_the_card(line)
      lines = [ line ]
      lines << "It was the third time a payment couldn't be held, so the weekly lessons have stopped too." if @data["series_ended"]
      lines << "You can book it again."
      lines << "#{other_weeks}." if other_weeks
      Message.new(subject: "#{whose.upcase_first} lesson on #{day} is cancelled", lines: lines,
                  button: "Book again", url: WebAddress.url(@lesson.coach_profile.slug))
    end

    def hold_lost
      return still_out_of_reach if @data["out_of_reach"]

      Message.new(subject: "Fix the payment for #{whose} lesson on #{day}",
                  lines: [ "We can't hold #{Copy.money(@data.fetch('amount_cents'))} on your card any more for #{whose} lesson " \
                           "with #{coach} on #{day_time}.",
                           "Fix it now. Until it's held, #{coach} can call the lesson off." ],
                  button: "Fix the payment", url: WebAddress.url("account/pay/#{@lesson.id}"))
    end

    # Nothing for them to fix: Airwallex can't be reached.
    def still_out_of_reach
      Message.new(subject: "The payment for #{whose} lesson on #{day} isn't held yet",
                  lines: [ "HiCoach can't reach the bank to hold #{Copy.money(@data.fetch('amount_cents'))} for #{whose} lesson with #{coach} on #{day_time}. " \
                           "Nothing is wrong with your card, and there is nothing you need to do.",
                           "HiCoach keeps trying. Until it's held, #{coach} can call the lesson off." ],
                  button: "See the lesson", url: WebAddress.url("home/lessons/#{@lesson.id}"))
    end

    def unpaid
      waiting = Credits::AfterPayment.waiting_minutes(@lesson, now: Time.current)
      Message.new(subject: "#{whose.upcase_first} lesson on #{day} isn't paid for yet",
                  lines: [ "#{Copy.money(@data.fetch('amount_cents'))} for #{whose} lesson with #{coach} on #{day_time} isn't paid yet.",
                           "You can't book another lesson until it's paid.",
                           ("Once it's paid, you get #{Copy.credits(waiting)} for the weather, for booked or new lessons with #{coach}." if waiting.positive?) ].compact,
                  button: "Pay now", url: WebAddress.url("account/card"))
    end

    # Payments::CardGrace: no card saved, one that didn't move from the old app, or one that moved and was declined.
    def card_missing
      return cards_missing if @data["lessons"]
      return place_card_missing if @data["place_id"]
      return pay_now if @data["pay_now"]

      why, card, button = why_card
      Message.new(subject: "Add #{card} to keep #{whose} lesson on #{day}",
                  lines: [ @data["longer"] && !@data["declined"] ? longer : "#{why}, so the payment for #{whose} lesson with #{coach} on #{day_time} can't be held yet.",
                           "Add #{card} #{passed?(@data) ? 'now' : "by #{Copy.day_time(add_by(@data))}"}, or the lesson is cancelled." ],
                  button: button, url: WebAddress.url("account/card"))
    end

    # The same for a place in a group class.
    def place_card_missing
      place = GroupClassPlace.find(@data["place_id"])
      why, card, button = why_card
      Message.new(subject: "Add #{card} to keep #{Emails.whose(place.learner, @notification.user)} place in the class on #{Copy.day(place.starts_at)}",
                  lines: [ "#{why}, so the payment for #{place_name(place)} can't be held yet.",
                           "Add #{card} #{passed?(@data) ? 'now' : "by #{Copy.day_time(add_by(@data))}"}, or the place is given up." ],
                  button: button, url: WebAddress.url("account/card"))
    end

    # "your place in Beginners' clinic with Daniel on Tue 22 Dec, 8:00 am"
    def place_name(place)
      "#{Emails.whose(place.learner, @notification.user)} place in #{place.group_class.shown_title} " \
        "with #{Copy.first_name(place.coach_profile.user.name)} on #{Copy.day_time(place.starts_at)}"
    end

    # What is wrong with the card, what to add, and the button's words.
    def why_card
      @data["declined"] ? [ "Your card was declined", "another card", "Add a new card" ] :
                          [ no_card, "your card", "Add your card" ]
    end

    # The same for several lessons and places at once: each with the time it needs the card by, or what is taken for it. One that
    # has its money or was cancelled since is left out.
    def cards_missing
      lessons = Lesson.where(id: @data["lessons"].pluck("id")).includes(:learner, coach_profile: :user).index_by(&:id)
      places = GroupClassPlace.where(id: @data["lessons"].pluck("place_id")).includes(:learner, group_class: { coach_profile: :user }).index_by(&:id)
      asks = @data["lessons"].select { self.class.ask_open?(_1, Time.current) }.presence || @data["lessons"]
      one = asks.one?
      noun = asks.any? { _1["place_id"] } ? "booking" : "lesson"
      why, card, button = why_card
      Message.new(subject: "Add #{card} for #{asks.size} #{noun.pluralize(asks.size)}",
                  lines: [ "#{why}. #{one ? "This #{noun} needs" : "These #{noun}s need"} #{@data['declined'] ? 'another one' : 'one'}:",
                           *asks.filter_map { |ask|
                             if (lesson = lessons[ask["id"]]) then lesson_needs_card(lesson, ask)
                             elsif (place = places[ask["place_id"]]) then "#{place_name(place).upcase_first} is given up #{unless_by(ask)}."
                             end
                           } ],
                  button: button, url: WebAddress.url("account/card"))
    end

    # Why there is no card to hold. Somebody from the old app may have had one there, which HiCoach doesn't keep: the words
    # are true for them either way (CardPage::OLD_CARD).
    def no_card
      return "Your saved card can't be used any more" if @data["card_ended"]

      here = !@notification.user.moved_from_v1? || @data["lessons"].to_a.any? { _1["longer"] }
      here ? "You have no card saved" : "You have no card saved in the new HiCoach app"
    end

    # Payments::MadeLonger. What was changed is in the notice before this one (lesson_changed_by_hicoach).
    def longer
      "Since HiCoach changed #{whose} lesson with #{coach} on #{day_time}, #{Copy.money(@data.fetch('amount_cents'))} of it " \
        "isn't paid yet, and you have no card saved."
    end

    def lesson_needs_card(lesson, ask)
      whose = Emails.whose(lesson.learner, @notification.user).upcase_first
      name = "#{whose} lesson with #{Copy.first_name(lesson.coach_profile.user.name)} on #{Copy.day_time(lesson.starts_at)}"
      return "#{name} goes ahead, and #{Copy.money(ask.fetch('amount_cents'))} is taken when it ends." if ask["pay_now"]

      "#{name} is cancelled #{unless_by(ask)}."
    end

    def unless_by(ask) = passed?(ask) ? "unless you add a card now" : "if there is no card by #{Copy.day_time(add_by(ask))}"

    def add_by(ask) = Time.zone.parse(ask.fetch("add_by"))
    # An email can go hours late, and a lesson is cancelled some minutes after its time.
    def passed?(ask) = add_by(ask) <= Time.current

    # The same, for a lesson too close to the move to be cancelled for its card (Payments::CardGrace.paid_at_once).
    def pay_now
      why, card, button = why_card
      Message.new(subject: "Add #{card} to pay for #{whose} lesson on #{day}",
                  lines: [ @data["longer"] && !@data["declined"] ? longer : "#{why}, so #{whose} lesson with #{coach} on #{day_time} isn't paid for yet.",
                           "The lesson goes ahead. Add #{card} now, and #{Copy.money(@data.fetch('amount_cents'))} is taken when it ends." ],
                  button: button, url: WebAddress.url("account/card"))
    end
  end
end
