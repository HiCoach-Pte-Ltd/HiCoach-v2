module Emails
  # What became of something a student asked a coach for, emailed by the rule of Emails::Cancelled when no notice
  # reached their phone (question Q27): someone who only uses hicoach.app otherwise doesn't know
  # whether to turn up. One email for each request; a weekly lesson is one request. To whoever the notice is for:
  # the one who pays, and the other parent when they asked.
  #
  #   booking_accepted, series_accepted   the coach accepted a lesson, a weekly lesson or a class
  #   booking_declined, series_declined   the coach declined it
  #   request_expired                     the coach didn't answer in time
  #   reschedule_accepted, reschedule_declined, reschedule_lapsed   the same for a lesson they asked to move
  #   time_taken                          the coach accepted someone else for the time, of either kind
  #   lesson_booked_by_coach              the coach booked a lesson as confirmed: they may not know of it at all
  module Answered
    KINDS = %w[booking_accepted booking_declined series_accepted series_declined request_expired time_taken
               reschedule_accepted reschedule_declined reschedule_lapsed lesson_booked_by_coach].freeze

    # Told with the lesson's time as the email leaves, not as the notice was written: it can have moved since.
    TIMES_NOW = %w[booking_accepted lesson_booked_by_coach].freeze

    # Not the coach's own notice (a student answered their request), nor one about a lesson nobody asked for: the
    # coach sent it as a link, and accepting that is emailed by itself (LinkAccepted). A lesson the coach booked as
    # confirmed is told by lesson_booked_by_coach alone, a weekly one too.
    def self.wanted?(notification)
      lesson, series = notification.lesson, notification.recurring_series
      about = lesson || series
      return false if about.nil? || notification.user_id == about.coach_profile.user_id
      return lesson&.status == "confirmed" if notification.kind == "reschedule_accepted"
      return lesson.status != "cancelled" if %w[booking_accepted lesson_booked_by_coach].include?(notification.kind)
      return true if notification.kind.start_with?("reschedule_") || lesson&.status == "confirmed"

      [ lesson&.lesson_link, (lesson&.recurring_series || series)&.then { _1.lesson_link || _1.coach_confirmed_at } ].none?
    end

    # Asked again as the email goes, up to 5 minutes after the notice (Emails::Cancelled.after_push) and later when the
    # mail server is down: whether what it says is no longer so. Read last, it would send someone to the wrong time.
    # What changed it has its own notice.
    def self.old_news?(notification)
      return false unless KINDS.include?(notification.kind)
      return true unless Emails.theirs?(notification)

      lesson = notification.lesson
      case notification.kind
      when "reschedule_accepted" then lesson&.status != "confirmed" || (!moved_there?(notification, lesson) && later_moved_there(notification, lesson).none?)
      # "Your lesson stays on ...": not once it is off, or has moved after all.
      when "reschedule_declined", "reschedule_lapsed" then lesson&.status != "confirmed" || moved_since?(notification, lesson)
      when "time_taken" then lesson&.status == "confirmed" && moved_since?(notification, lesson)
      when *TIMES_NOW then lesson&.status == "cancelled" || lesson&.ends_at&.past? || out_of_class?(lesson)
      when "series_accepted" then %w[cancelled ended].include?(notification.recurring_series&.status) || out_of_class?(notification.recurring_series)
      else false
      end
    end

    # Whether the lesson is at the time that was accepted.
    def self.moved_there?(notification, lesson) = lesson.starts_at == Time.zone.parse(notification.data["starts_at"])

    # Of a weekly lesson moved from a day on: the later ones at the day and time that was accepted. They are still news
    # when only the first has moved again.
    # shortcut: with the first cancelled nothing is emailed of the later ones, change wanted? too if it ever happens.
    def self.later_moved_there(notification, lesson)
      return [] unless notification.data.key?("skipped_dates") && lesson.recurring_series_id

      told = Time.zone.parse(notification.data["starts_at"]).strftime("%a %H:%M")
      Lesson.where(recurring_series_id: lesson.recurring_series_id, status: "confirmed").where("starts_at > ?", lesson.starts_at)
            .select { _1.starts_at.in_time_zone.strftime("%a %H:%M") == told }
    end

    # Moved by an accepted request, the student's or the coach's, or by HiCoach's staff.
    def self.moved_since?(notification, lesson)
      lesson.reschedule_requests.where(status: "accepted").exists?(answered_at: notification.created_at..) ||
        LessonChange.where(lesson: lesson, created_at: notification.created_at..).any? { _1.was["starts_at"] != _1.became["starts_at"] }
    end

    # A request the coach accepted as a group class keeps its row as "class_made" whatever happens to the class: whether
    # that class is off since, or the learner has left it. A weekly class goes on when only one of its weeks is off.
    def self.out_of_class?(request)
      return false unless request&.status == "class_made"

      made = request.is_a?(RecurringSeries) ? request.group_class_series : request.group_class
      going_on = made.is_a?(GroupClassSeries) ? made.status == "active" && made.members.confirmed : made.status == "open" && made.places.confirmed
      !going_on || !going_on.exists?(learner_id: request.learner_id)
    end

    # The notice's words, and its one button. nil for old news.
    def self.message(notification)
      return if old_news?(notification)

      words = Push::Words.new(notification).message(as_sent: TIMES_NOW.exclude?(notification.kind)) or return

      Message.new(subject: words.title, lines: [ words.body, again_line(notification) ].compact, **button(words.address))
    end

    # Under a weekly lesson's new time, when its first lesson has moved again.
    def self.again_line(notification)
      lesson = notification.lesson
      return if notification.kind != "reschedule_accepted" || moved_there?(notification, lesson)

      "This has changed again: #{Emails.whose(lesson.learner, notification.user)} first lesson is now on #{Copy.day_time(lesson.starts_at)}."
    end

    # The page on hicoach.app that the app's address is for.
    def self.button(address)
      case address
      when %r{\A/my/lessons/(.+)\z} then { button: "See the lesson", url: WebAddress.url("home/lessons/#{$1}") }
      when %r{\A/my/classes/(.+)\z} then { button: "See the class", url: GroupClass.find($1).url }
      when %r{\A/my/coaches/([^/]+)/book(\?.*)\z} then { button: Student::BookingPage::OTHER_TIMES_LABEL, url: WebAddress.url("#{$1}#{$2}") }
      when %r{\A/my/weeks/(.+)\z} then { button: Student::BookingPage::OTHER_TIMES_LABEL, url: WebAddress.url("home/weeks/#{$1}") }
      else Cancelled::LESSONS_BUTTON.call
      end
    end
    private_class_method :button, :again_line, :moved_there?, :later_moved_there, :moved_since?, :out_of_class?
  end
end
