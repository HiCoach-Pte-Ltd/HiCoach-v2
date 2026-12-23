module Emails
  # A lesson the student booked gets another place or time, or the coach asks to move it, emailed by the rule of
  # Emails::Cancelled when no notice reached their phone (question Q67, waits for Joshua): someone who only uses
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

    # The notice's own words, and for a request what the lesson's page says happens without an answer.
    def self.message(notification)
      words = Push::Words.for(notification) or return

      request = Student::RequestCard.for(notification.lesson, notification.user, now: Time.current) if notification.kind == "reschedule_proposed"
      Message.new(subject: words.title, lines: [ words.body, request&.stays_line ].compact,
                  button: "See the lesson", url: WebAddress.url("home/lessons/#{notification.lesson_id}"))
    end
  end
end
