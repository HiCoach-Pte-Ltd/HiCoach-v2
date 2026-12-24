module Emails
  # The email to whoever accepts a lesson link: the lesson, and a link to find it again (question Q27, second part, waits for
  # Joshua). One for each link, a weekly lesson's too. The coach's link is somewhere in a chat, and no notice goes to
  # the person who accepts, so it goes by the phone alone: none to somebody with HiCoach on a phone that takes its
  # notices, by the rule of Emails::Cancelled. The app has the lesson.
  module LinkAccepted
    # Called by LessonLinks::Confirm. A fault here never stops the booking.
    def self.send_for(link, user)
      ActiveRecord.after_all_transactions_commit { queue(link, user) }
    end

    def self.queue(link, user)
      return if !Emails.can_reach?(user) || Push.phones(user).exists?(last_seen_at: Cancelled::PHONE_USED.ago..)

      LinkAcceptedMailer.accepted(link, user).deliver_later
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { email_not_sent: "Lesson link #{link.id}" })
    end
    private_class_method :queue

    # The link page's own words. nil when it isn't booked any more as the email leaves, which can be hours later.
    # The place without its court or unit number: that is on the lesson's page.
    def self.message(link, user, now:)
      page = LessonLinks::Page.new(link, user, now: now)
      return if page.state != :confirmed || page.over?

      place = page.lesson.location_name
      Message.new(subject: page.title, lines: [ "#{page.heading}.", page.confirmed_line, *page.weeks_off.map(&:line), ("Place: #{place}." if place) ].compact,
                  button: "See the lesson", url: WebAddress.url("home/lessons/#{page.lesson_to_see_id}"))
    end
  end
end
