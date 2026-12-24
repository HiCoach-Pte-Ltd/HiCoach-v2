module Emails
  # The one email about credit moved from the old app that expires soon (question Q88, waits for Joshua). It goes with the
  # notice of the same (Credits::EndsSoon), under the rules of every reminder email (Urgent): to nobody who stopped them,
  # and not when the notice reached the person's phone.
  module MovedCredit
    KIND = Credits::EndsSoon::KIND

    # moved: the batches from the old app among those the notice counts.
    def self.wanted?(notification) = notification.data["moved"].present? && Emails.reminds?(notification.user)

    # All of the moved credit was booked, paid back or given a later last day since the notice.
    def self.none_left?(notification)
      CreditBatch.where(id: notification.data["moved"], expires_on: notification.data["expires_on"]).none? { _1.left_minutes.positive? }
    end

    # The notice's own words. The button leads to the coach's times only when the person can book with them.
    def self.message(notification)
      data = notification.data
      button, page = data["why_not"] ? [ "Open HiCoach", "home" ] : [ "Book a lesson", data.fetch("coach_slug") ]
      Message.new(subject: "Your credit with #{Copy.first_name(data.fetch('coach_name'))} expires soon", lines: [ said(notification) ],
                  button: button, url: WebAddress.url(page))
    end

    # As of today: an email can leave a day after the notice, when "tomorrow" is wrong.
    def self.said(notification)
      today = notification.dup.tap { _1.data = _1.data.merge("today" => Credits.today(Time.current).iso8601) }
      Push::Words.new(today).message(as_sent: false).body
    end
    private_class_method :said
  end
end
