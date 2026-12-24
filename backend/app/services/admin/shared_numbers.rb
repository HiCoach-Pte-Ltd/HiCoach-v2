module Admin
  # A WhatsApp number that sits on more than one account (question P45, waits for Joshua). Apple's
  # "Hide My Email" can leave someone with a second, empty account; when they type the WhatsApp
  # number their first account already has, only staff are told, so they can point the person back to
  # their first account. The person is never told: families share one number, and telling them would
  # tell anyone whose number is known.
  module SharedNumbers
    # The other logins with the same WhatsApp number as this one, newest first. None when the login
    # has no number.
    def self.others(user)
      return User.none if user.whatsapp_number.blank?

      User.where(whatsapp_number: user.whatsapp_number).where.not(id: user.id)
          .includes(:coach_profile).order(created_at: :desc)
    end
  end
end
