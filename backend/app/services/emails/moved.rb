module Emails
  # A lesson the student booked gets another place or time, or the coach asks to move it, emailed by the rule of
  # Emails::Cancelled when no notice reached their phone (Joshua, Q67): someone who only uses
  # hicoach.app could otherwise turn up at the old place or time.
  #
  #   lesson_place_changed, distance_charge_changed   the coach changed the place; the second when that changes the charge
  #   lesson_changed_by_hicoach                       staff changed the time, the length or the place
  #   reschedule_proposed                             the coach asked to move the lesson, and waits for an answer
  module Moved
    KINDS = %w[lesson_place_changed distance_charge_changed lesson_changed_by_hicoach reschedule_proposed].freeze

    # Not the coach's own notice, nor once the lesson is over or off, or the request is answered or taken back.
    def self.wanted?(notification)
      lesson = notification.lesson
      return false unless lesson&.status == "confirmed" && lesson.ends_at.future? && notification.user_id != lesson.coach_profile.user_id

      notification.kind != "reschedule_proposed" || lesson.reschedule_requests.exists?(status: "waiting", requested_by_id: lesson.coach_profile.user_id)
    end

    # The notice's own words, and for a request what the lesson's page says happens without an answer. nil when the lesson
    # is over or off as the email leaves, which can be a day later, or the request is answered. A place or time that changed
    # again since is still sent: now_line says how it is now.
    def self.message(notification)
      return unless Emails.theirs?(notification) && wanted?(notification)
      return if notification.kind == "reschedule_proposed" && old_news?(notification)

      words = Push::Words.for(notification) or return

      more = if notification.kind == "reschedule_proposed"
        Student::RequestCard.for(notification.lesson, notification.user, now: Time.current)&.stays_line
      else now_line(notification)
      end
      Message.new(subject: words.title, lines: [ words.body, more ].compact,
                  button: button(notification), url: WebAddress.url("home/lessons/#{notification.lesson_id}"))
    end

    def self.button(notification)
      return "See the lesson" unless notification.kind == "reschedule_proposed"

      "Answer #{Copy.first_name(notification.lesson.coach_profile.user.name)}"
    end

    # Asked when the email goes, which can be 5 minutes after the notice: whether a later notice says all that this one
    # does, or nothing it says is so any more. Read last, it would send someone to the wrong court.
    def self.old_news?(notification)
      return false unless KINDS.include?(notification.kind)
      return true unless Emails.theirs?(notification)

      later = Notification.where(user_id: notification.user_id, lesson_id: notification.lesson_id).where("created_at > ?", notification.created_at)
      return later.exists?(kind: "reschedule_proposed") if notification.kind == "reschedule_proposed"

      told = told(notification)
      return true if later.where(kind: KINDS - %w[reschedule_proposed]).any? { |one| (told - told(one)).empty? && one.data["lessons"].to_i >= notification.data["lessons"].to_i }

      told.any? && [ notification.lesson, *later_lessons(notification) ].none? { |lesson| told.any? { so?(_1, notification, lesson) } }
    end

    # What the notice says is new: of :time, :place and :charge.
    def self.told(notification)
      data = notification.data
      return [ :place, (:charge if notification.kind == "distance_charge_changed") ].compact unless notification.kind == "lesson_changed_by_hicoach"

      [ (:time if data.values_at("starts_at", "ends_at") != data.values_at("was_starts_at", "was_ends_at")),
        (:place if data.values_at("location_name", "location_detail") != data.values_at("was_location_name", "was_location_detail")),
        (:charge if data.key?("surcharge_cents") && !data["surcharge_later_only"]) ].compact
    end

    # Whether what the notice said is new is still so for this lesson: the notice's own, or a later one of the weekly lesson.
    def self.so?(what, notification, lesson)
      data = notification.data
      case what
      when :place then Places.words(lesson.location_name, lesson.location_detail) == Places.words(data["location_name"], data["location_detail"])
      when :charge then lesson.surcharge_cents == (data["new_cents"] || data["surcharge_cents"])
      else
        said = data.values_at("starts_at", "ends_at").map { Time.zone.parse(_1) }
        now = [ lesson.starts_at.in_time_zone, lesson.ends_at.in_time_zone ]
        said, now = [ said, now ].map { |times| times.map { _1.strftime("%a %H:%M") } } if lesson.id != notification.lesson_id
        said == now
      end
    end

    def self.later_lessons(notification)
      lesson = notification.lesson
      return [] unless notification.data["lessons"].to_i > 1 && lesson.recurring_series_id

      Lesson.where(recurring_series_id: lesson.recurring_series_id, status: "confirmed").where("starts_at > ?", lesson.starts_at).to_a
    end

    # For a notice that is only partly so: "This has changed again: your lesson is now on Mon 14 Dec, 7:00 pm, at Bishan."
    def self.now_line(notification)
      lesson = notification.lesson
      told = told(notification)
      return if told.all? { so?(_1, notification, lesson) }

      place = Places.words(lesson.location_name, lesson.location_detail)
      charge = "with #{lesson.surcharge_cents.positive? ? "a distance charge of #{Copy.money(lesson.surcharge_cents)}" : 'no distance charge'}" if told.include?(:charge)
      "This has changed again: #{[ "#{Emails.whose(lesson.learner, notification.user)} lesson is now on #{Copy.day_time(lesson.starts_at)}", place ? "at #{place}" : 'with no place set', charge ].compact.join(', ')}."
    end
    private_class_method :told, :so?, :later_lessons, :now_line
  end
end
