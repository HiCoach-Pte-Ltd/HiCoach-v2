module Admin
  # Staff correct a person's name from their page, because they asked: with a typed reason, and a record of who did it,
  # when, and the name before (AccountSwitch). It changes what the person's own "Your name" changes (User#take_name!):
  # the booking link, the email and their children's names stay. The person isn't told.
  module Names
    REASON_MAX = 200

    def self.correct(user, name:, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused.new("Write why #{user.name}'s name is changed.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{REASON_MAX} characters.", field: :reason) if reason.length > REASON_MAX

      user.with_lock do
        raise Refused, "#{user.name}'s account is closed, so its name can't be changed." if Identity::Access.closed?(user)

        old = user.name
        raise Refused.new("The name is already #{old}.", field: :name) if User.given_name(name) == old

        user.take_name!(name)
        note = "\"#{old.truncate(User::NAME_MAX)}\" became \"#{user.name}\". #{reason}"
        AccountSwitch.create!(user: user, staff: by, action: "renamed", note: note, created_at: now)
      end
      user
    rescue ::Requests::Refused => e
      raise Refused.new(e.message, field: :name)
    end
  end
end
