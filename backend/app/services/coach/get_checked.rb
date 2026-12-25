module Coach
  # How a coach gets the "Verified Coach" mark (question Q83, waits for Joshua): they write to HiCoach on WhatsApp, and
  # staff look at the ID and the coaching certificate on a video call (docs/staff-handbook.md, chapter 11). No picture of
  # an ID is sent or kept. Shown in Settings, and on a package while "Paid upfront" is closed.
  module GetChecked
    TITLE = "Get the Verified Coach mark".freeze

    # {title, line, button, url} for a coach without the mark (Coach::Badge), or nil. url: a WhatsApp chat with HiCoach
    # with the first message written.
    def self.for(coach)
      return if coach.verified?

      look_at = coach.id_checked? ? "your coaching certificate" : "your ID and coaching certificate"
      { title: TITLE,
        line: "Message us on WhatsApp. We look at #{look_at} on a short video call. Please don't send pictures of your ID.",
        button: WhatsappNumber::MESSAGE_HICOACH,
        url: "#{WhatsappNumber.hicoach_url}?text=#{ERB::Util.url_encode(message(coach))}" }
    end

    def self.message(coach)
      "Hi HiCoach, I'd like to get the Verified Coach mark. My name on HiCoach is #{coach.user.name}. When can we have a short video call?"
    end
    private_class_method :message
  end
end
