module Emails
  # The reminders that are also emailed: the ones where a student loses the lesson, or can't book
  # again, if they don't act (decided 9 Dec 2026). Students use the website with no app installed,
  # and the website sends no push, so without the email they would not hear at all.
  #
  #   lesson_needs_approval  the bank wants to approve the payment, by a time
  #   lesson_hold_failed     the payment couldn't be held, so the lesson is cancelled
  #   lesson_hold_lost       the hold was lost close to the lesson, so the coach can call it off
  #   lesson_unpaid          the lesson went ahead and isn't paid for
  #   class_needs_approval, class_place_lost, class_unpaid   the same for a place in a group class
  #                          (UrgentClass)
  #   class_place_given, class_place_missed   a class's waiting list gave them a place, which they pay
  #                          for without being asked again, or passed them over
  #   class_month_unpaid, class_month_lost   a month of a weekly class isn't paid, or the place went with it
  #   package_renewal_declined   a package's auto-renew didn't go through, so it is bought again by hand
  #   package_renewal_needs_approval   the bank wants the student to approve a package's renewal
  #
  # Only the person paying is emailed, never the coach, and not someone who stopped reminder emails
  # with the link at the foot of one. Once the phone app sends push, a person with the app can be
  # left out here.
  class Urgent
    KINDS = %w[lesson_needs_approval lesson_hold_failed lesson_hold_lost lesson_unpaid].freeze
    PACKAGE_KINDS = %w[package_renewal_declined package_renewal_needs_approval].freeze

    # Queues the email for a notification that has just been recorded, when it is one of these.
    # A fault here never stops what recorded the notification.
    def self.send_for(notification)
      return unless wanted?(notification)

      notification.update_columns(emailed_at: Time.current)
      # After the notification is saved for good: the mail is written by another process.
      ActiveRecord.after_all_transactions_commit { ReminderMailer.urgent(notification).deliver_later }
    rescue StandardError => e
      Rails.logger.error("Reminder email for notification #{notification.id} not queued: #{e.class}: #{e.message}")
    end

    def self.wanted?(notification)
      return package_wanted?(notification) if PACKAGE_KINDS.include?(notification.kind)

      about = UrgentClass::KINDS.include?(notification.kind) ? UrgentClass.place(notification) : notification.lesson
      user = notification.user
      (KINDS + UrgentClass::KINDS).include?(notification.kind) && about.present? && user.id == about.payer_id &&
        Emails.reminds?(user)
    end

    # The student who bought the package, unless they stopped reminder emails.
    def self.package_wanted?(notification)
      purchase = PackagePurchase.find_by(id: notification.data["purchase_id"])
      purchase.present? && purchase.payer_id == notification.user_id && Emails.reminds?(notification.user)
    end

    def self.message(notification)
      if PACKAGE_KINDS.include?(notification.kind)
        return notification.kind == "package_renewal_declined" ? package_declined(notification.data) : package_approve(notification.data)
      end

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
      end
    end

    private

    def day = Copy.day(@lesson.starts_at)
    def day_time = Copy.day_time(@lesson.starts_at)
    def coach = Copy.first_name(@lesson.coach_profile.user.name)

    def whose = Emails.whose(@lesson.learner, @notification.user)

    def needs_approval
      by = Time.zone.parse(@data.fetch("approve_by"))
      Message.new(subject: "Approve the payment for #{whose} lesson on #{day}",
                  lines: [ "Your bank wants to approve the payment for #{whose} lesson with #{coach} on #{day_time}.",
                           "Approve it by #{Copy.day_time(by)}, or the lesson is cancelled." ],
                  button: "Approve the payment", url: WebAddress.url("account/pay/#{@lesson.id}"))
    end

    def hold_failed
      # Not every failed hold is the card's fault: the bank's approval may be missing, or Airwallex down.
      failed = @data["card_failed"]
      why = failed ? "Your card failed" : "We couldn't hold the payment"
      lines = [ "#{why}, so #{whose} lesson with #{coach} on #{day_time} is cancelled. Nothing was charged." ]
      lines << "It was the third time, so the weekly lessons have stopped too." if @data["series_ended"]
      lines << (failed ? "You can book it again with a new card." : "Check your card, then book again.")
      Message.new(subject: "#{whose.upcase_first} lesson on #{day} is cancelled", lines: lines,
                  button: failed ? "Add a new card" : "Check your card", url: WebAddress.url("account/card"))
    end

    def hold_lost
      Message.new(subject: "Fix the payment for #{whose} lesson on #{day}",
                  lines: [ "We can't hold #{Copy.money(@data.fetch('amount_cents'))} on your card any more for #{whose} lesson " \
                           "with #{coach} on #{day_time}.",
                           "Fix it now. Until it's held, #{coach} can call the lesson off." ],
                  button: "Fix the payment", url: WebAddress.url("account/pay/#{@lesson.id}"))
    end

    def unpaid
      Message.new(subject: "#{whose.upcase_first} lesson on #{day} isn't paid for yet",
                  lines: [ "#{Copy.money(@data.fetch('amount_cents'))} for #{whose} lesson with #{coach} on #{day_time} isn't paid for yet.",
                           "You can't book another lesson until it's paid." ],
                  button: "Pay now", url: WebAddress.url("account/card"))
    end
  end
end
