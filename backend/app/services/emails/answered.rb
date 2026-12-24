module Emails
  # What became of something a student asked a coach for, emailed by the rule of Emails::Cancelled when no notice
  # reached their phone (question Q27, waits for Joshua): someone who only uses hicoach.app otherwise doesn't know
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

    # The notice's own words, and its one button.
    def self.message(notification)
      words = Push::Words.for(notification) or return

      Message.new(subject: words.title, lines: [ words.body ], **button(words.address))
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
    private_class_method :button
  end
end
