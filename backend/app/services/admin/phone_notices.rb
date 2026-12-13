module Admin
  # The words of the "Phone notices" section on a coach's and a student's page
  # (admin/shared/_phone_notices): the person's phones and their last pushes (PushMessage).
  module PhoneNotices
    SHOWN = 50

    OUTCOMES = {
      "sent" => "Sent",
      "recorded_only" => "Recorded only: this server has no Firebase project yet, so nothing was sent",
      "failed" => "Failed"
    }.freeze

    def self.platform(phone) = phone.platform == "ios" ? "iPhone" : "Android"

    def self.outcome(push) = OUTCOMES.fetch(push.outcome)
  end
end
