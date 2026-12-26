module Coach
  # How a coach gets the "Verified Coach" mark (Q83): they write to HiCoach on WhatsApp, and
  # staff look at the ID and the coaching certificate on a video call (docs/staff-handbook.md, chapter 11). No picture of
  # an ID is sent or kept. Shown in Settings, and on a package while "Paid upfront" is closed. The same call opens a coach's
  # first payout (Payouts::IdFirst), for which the ID is enough.
  module GetChecked
    TITLE = "Get the Verified Coach mark".freeze
    ID_TITLE = "Get your ID checked".freeze

    # {title, line, button, url} for a coach without the mark (Coach::Badge), or with the old app's mark and a first payout
    # that waits; else nil. url: a WhatsApp chat with HiCoach with the first message written.
    def self.for(coach)
      waits = Payouts::IdFirst.waits?(coach)
      return if coach.verified? && !waits

      { title: coach.verified? ? ID_TITLE : TITLE,
        line: "Message us on WhatsApp. We look at #{look_at(coach)} on a short video call. " \
              "#{"For your first payout your ID is enough. " if waits}" \
              "Please don't send pictures of your ID.",
        button: WhatsappNumber::MESSAGE_HICOACH,
        url: "#{WhatsappNumber.hicoach_url}?text=#{ERB::Util.url_encode(message(coach, waits))}" }
    end

    def self.look_at(coach)
      if coach.id_checked? then "your coaching certificate"
      elsif coach.verified? then "your ID"
      else "your ID and coaching certificate"
      end
    end
    private_class_method :look_at

    def self.message(coach, waits)
      "Hi HiCoach, I'd like to get #{waits ? 'my ID checked' : 'the Verified Coach mark'}. My name on HiCoach is #{coach.user.name}. When can we have a short video call?"
    end
    private_class_method :message
  end
end
