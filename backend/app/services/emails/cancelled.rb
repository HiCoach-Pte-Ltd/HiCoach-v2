module Emails
  # The email when a coach cancels a lesson or a group class and no notice reached the student's phone
  # (Joshua, 23 Dec 2026, as an exception to his rule on emails; spec, "Notifications", Channels): someone
  # who only uses hicoach.app could otherwise turn up at the court. To the person who booked, one for each
  # cancellation: weekly lessons, skipped weeks or a holiday that cancel ten lessons are one email. It is
  # not a reminder, so it goes to someone who stopped those too, and has no link that stops it.
  #
  #   lesson_cancelled_by_coach   a lesson, or a weekly lesson from a day on
  #   week_skipped                weeks of a weekly lesson the coach skipped: a notice for each week
  #   coach_holiday, coach_holiday_changed   the lessons in a holiday, or in the days added to one
  #   class_cancelled             a class, or a weekly class from a day on, that the coach cancelled, also for
  #                               the weather or a holiday, or that closed because too few people joined or the
  #                               student who started it left (question Q22). Not one HiCoach closed with an account.
  #
  # And, by the same rule, when a cancelled lesson is back on (question Q21): the person may not come, and pays.
  #
  #   coach_holiday_removed, coach_holiday_changed   the lessons back on because the holiday was taken away or shortened
  #
  # To the coach too, by the same rules (Q65), so that nobody waits at a court for a lesson that isn't on:
  #
  #   lesson_hold_failed          a lesson HiCoach cancelled because no card was saved, or the payment couldn't be held
  #   class_place_lost            the same for a place in a class, when it was the last one in it
  #
  # And a lesson that gets another place or time, or that the coach asks to move (Emails::Moved), and what became of
  # something the student asked for (Emails::Answered).
  class Cancelled
    KINDS = %w[lesson_cancelled_by_coach week_skipped coach_holiday coach_holiday_changed coach_holiday_removed class_cancelled].concat(Moved::KINDS, Answered::KINDS).freeze
    COACH_KINDS = %w[lesson_hold_failed class_place_lost].freeze
    CLASS_REASONS = %w[coach weather holiday too_few starter].freeze
    # Firebase takes a push for a phone whose app was deleted for some days before it knows, so a phone that
    # hasn't opened HiCoach this long doesn't count as reached: better an email too many than none.
    PHONE_USED = 7.days
    # One cancellation's notices are saved together, moments apart.
    TOGETHER = 1.minute

    def self.about?(notification) = KINDS.include?(notification.kind) || for_coach?(notification)

    # A notice of COACH_KINDS goes to the payer as well, whose email is Urgent's.
    def self.for_coach?(notification)
      COACH_KINDS.include?(notification.kind) && notification.user_id == (notification.lesson || group_class(notification))&.coach_profile&.user_id &&
        notification.user_id != (notification.lesson || UrgentClass.place(notification))&.payer_id
    end

    # Whether this notice says something was cancelled, is back on or moves, that this email is about, to someone HiCoach can email.
    def self.wanted?(notification)
      about?(notification) && worth_it?(notification) && Emails.can_reach?(notification.user)
    end

    def self.worth_it?(notification)
      data = notification.data
      case notification.kind
      # A lesson link the coach took back was never booked.
      when "lesson_cancelled_by_coach" then !data["link_withdrawn"]
      when "week_skipped" then data["reason"] == "coach"
      when "coach_holiday" then data["skipped_dates"].present?
      when "coach_holiday_changed", "coach_holiday_removed" then data.values_at("cancelled_dates", "classes", "back_dates").any?(&:present?)
      when "class_cancelled" then CLASS_REASONS.include?(data["reason"])
      when "lesson_hold_failed" then true
      # Read again as the email goes: somebody may have joined since.
      when "class_place_lost" then group_class(notification).joined.zero?
      when *Answered::KINDS then Answered.wanted?(notification)
      else Moved.wanted?(notification)
      end
    end

    # Called by Notify.record. A fault here never stops the cancellation.
    def self.send_for(notification)
      return unless wanted?(notification)

      ActiveRecord.after_all_transactions_commit { queue(notification) }
    rescue StandardError => e
      not_queued(notification, e)
    end

    # Waits for the push when one goes to a phone that counts, else sends now.
    def self.queue(notification)
      if Push.phones(notification.user).exists?(last_seen_at: PHONE_USED.ago..)
        UrgentEmailJob.set(wait: Urgent::PUSH_WAIT).perform_later(notification.id)
      else
        after_push(notification)
      end
    rescue StandardError => e
      not_queued(notification, e)
    end

    # One email for what no phone was told of this cancellation; the notices a phone was told are marked as
    # left out. So is one with nothing left to say: the holiday was taken away in the meantime, or the lesson has
    # moved again (Moved.old_news?, Answered.old_news?). The email is
    # queued first and noted after, as Urgent.deliver does.
    def self.after_push(notification)
      return unless wanted?(notification)

      told, untold = together(notification).partition { reached?(_1) || Push::Words.for(_1).nil? || never_knew?(_1) || Moved.old_news?(_1) || Answered.old_news?(_1) }
      mark(told, :email_skipped_at)
      return if untold.empty?

      CancelledMailer.cancelled(untold).deliver_later
      mark(untold, :emailed_at)
    end

    def self.reached?(notification) = Push.reached?(notification, seen_since: PHONE_USED.ago)

    # Whether it only says that lessons are back on, to someone nobody had told that they were off: the holiday was
    # taken away or shortened before a phone or an email had told them of it.
    def self.never_knew?(notification)
      data = notification.data
      return false if data["back_dates"].blank? || data.values_at("cancelled_dates", "classes").any?(&:present?)

      Notification.where(user_id: notification.user_id, kind: %w[coach_holiday coach_holiday_changed], created_at: ..notification.created_at).none? do |off|
        off.data["coach_name"] == data["coach_name"] && data["back_dates"].intersect?(off.data.values_at("skipped_dates", "cancelled_dates").flatten) &&
          ((off.emailed_at && off.emailed_at < notification.created_at) || reached?(off))
      end
    end

    # The notices of the same cancellation that are neither emailed nor left out yet.
    def self.together(notification)
      near = (notification.created_at - TOGETHER)..(notification.created_at + TOGETHER)
      Notification.where(user_id: notification.user_id, kind: [ *KINDS, *COACH_KINDS ], created_at: near, emailed_at: nil, email_skipped_at: nil)
                  .order(:created_at, :id).select { wanted?(_1) && act(_1) == act(notification) }
    end

    # What was cancelled at once: a coach's holiday, or weeks of one weekly lesson. Any other notice is a cancellation of its own.
    def self.act(notification)
      if notification.kind == "week_skipped" then [ :weeks, notification.recurring_series_id ]
      elsif notification.coach_holiday then [ :holiday, notification.coach_holiday.coach_profile_id ]
      elsif notification.data["reason"] == "holiday" then [ :holiday, group_class(notification)&.coach_profile_id ]
      else [ :one, notification.id ]
      end
    end

    def self.group_class(notification) = GroupClass.find_by(id: notification.data["group_class_id"])

    def self.mark(notifications, column)
      Notification.where(id: notifications.map(&:id)).update_all(column => Time.current)
    end

    def self.not_queued(notification, error)
      Rails.logger.error("Cancellation email for notification #{notification.id} not queued: #{error.class}: #{error.message}")
    end
    private_class_method :worth_it?, :queue, :reached?, :never_knew?, :together, :act, :group_class, :mark, :not_queued

    # What the email says: the notices' own words, with each lesson's day and time.
    def self.message(notifications)
      return Moved.message(notifications.first) if Moved::KINDS.include?(notifications.first.kind)
      return Answered.message(notifications.first) if Answered::KINDS.include?(notifications.first.kind)

      # The email can wait a day for the mail server, and somebody joins, or the class is over.
      notifications = notifications.reject { _1.kind == "class_place_lost" && (!worth_it?(_1) || group_class(_1).ends_at.past?) }
      said = notifications.sort_by { _1.data["date"].to_s }.filter_map { |notice| (words = words_for(notice)) && [ notice, words ] }
      return if said.empty?

      first, words = said.first
      Message.new(subject: subject(said), lines: said.flat_map { |notice, its| lines(notice, its) },
                  **(said.one? ? button(first, words) : LESSONS_BUTTON.call))
    end

    # A holiday's as things stand when the email leaves: it can be taken away or made shorter in the meantime. With the
    # hour of each lesson that is back on.
    def self.words_for(notice) = Push::Words.new(notice).message(as_sent: !notice.kind.start_with?("coach_holiday"), hours: true)

    LESSONS_BUTTON = -> { { button: "See your lessons", url: WebAddress.url("lessons") } }

    def self.subject(said)
      holiday = said.find { |notice, _| notice.kind.start_with?("coach_holiday") }
      if holiday && holiday.first.kind == "coach_holiday"
        # Taken away or shortened since: its title says what stays cancelled.
        return holiday.last.title.end_with?("cancelled") ? holiday.last.title : "#{holiday.last.title}, so lessons are cancelled"
      end
      return "#{holiday.last.title}, so lessons are back on" if holiday && holiday.first.data.values_at("cancelled_dates", "classes").all?(&:blank?)
      return "#{Copy.first_name(holiday.first.data.fetch('coach_name'))} is away, so lessons are cancelled" if holiday

      notice, words = said.first
      return "#{notice.lesson.coach_profile.short_name(notice.lesson.learner.name).upcase_first}'s lesson on #{Copy.day(notice.lesson.starts_at)} is cancelled" if notice.kind == "lesson_hold_failed"
      return "Nobody is in #{notice.data.fetch('title')} on #{Copy.day(Time.zone.parse(notice.data.fetch('starts_at')))} now" if notice.kind == "class_place_lost"
      return "No lesson on #{said.map { |n, _| Copy.day(Date.iso8601(n.data.fetch('date'))) }.to_sentence}" if said.many?
      return words.title unless notice.kind == "class_cancelled"

      starts = notice.data.fetch("starts_at").map { Copy.day(Time.zone.parse(_1)) }
      "#{notice.data.fetch('title')} is cancelled #{notice.data['every_week'] ? "from #{starts.first}" : "on #{starts.to_sentence}"}"
    end

    # A skipped week's own words don't say which week. A weekly lesson cancelled from a day on lists the others:
    # "Also cancelled: Sat 19 Dec, 9:00 am; Sat 26 Dec, 9:00 am."
    def self.lines(notice, words)
      return [ "#{words.title}. #{words.body}" ] if notice.kind == "week_skipped"
      return [ words.body, "Nobody else is in this class now." ] if notice.kind == "class_place_lost"

      later = Array(notice.data["lessons"]).drop(1).map { Copy.day_time(Time.zone.parse(_1["starts_at"])) }
      [ words.body, ("Also cancelled: #{later.join('; ')}." if later.any?) ].compact
    end

    def self.button(notice, words)
      case notice.kind
      # The coach's screens are only in the app.
      when *COACH_KINDS then {}
      when "lesson_cancelled_by_coach" then { button: "See the lesson", url: WebAddress.url("home/lessons/#{notice.lesson_id}") }
      when "class_cancelled" then { button: "See the class", url: class_url(notice) }
      when "week_skipped"
        week = words.address[%r{\A/my/weeks/(.+)\z}, 1]
        week ? { button: "Pick another time", url: WebAddress.url("home/weeks/#{week}") } : LESSONS_BUTTON.call
      else LESSONS_BUTTON.call
      end
    end

    # For one week of a weekly class the link names the week, so its page says that week is cancelled, not only when the
    # next class is.
    def self.class_url(notice)
      group_class = group_class(notice)
      one_week = group_class.weekly? && !notice.data["every_week"]
      one_week ? WebAddress.url(GroupClasses::Page.week_path(group_class).delete_prefix("/")) : group_class.url
    end
    private_class_method :words_for, :subject, :lines, :button, :class_url
  end
end
