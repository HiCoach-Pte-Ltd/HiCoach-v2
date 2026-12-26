module Coach
  # How a coach gets the "Verified Coach" mark (Q83): they send a picture of their ID in the app (IdPictures; D132), write to
  # HiCoach on WhatsApp, and staff look at the coaching certificate on a video call (docs/staff-handbook.md, chapter 11).
  # Shown in Settings, and on a package while "Paid upfront" is closed.
  module GetChecked
    TITLE = "Get the Verified Coach mark".freeze

    # {title, line, button, url} for a coach without the mark (Coach::Badge), or nil. url: a WhatsApp chat with HiCoach
    # with the first message written.
    def self.for(coach)
      return if coach.verified?

      id = " Send the picture of your ID under Settings, never on WhatsApp." unless coach.id_checked? || IdPictures.waiting?(coach)
      { title: TITLE,
        line: "Message us on WhatsApp. We look at your coaching certificate on a short video call.#{id}",
        button: WhatsappNumber::MESSAGE_HICOACH,
        url: "#{WhatsappNumber.hicoach_url}?text=#{ERB::Util.url_encode(message(coach))}" }
    end

    def self.message(coach)
      "Hi HiCoach, I'd like to get the Verified Coach mark. My name on HiCoach is #{coach.user.name}. When can we have a short video call?"
    end
    private_class_method :message
  end
end
