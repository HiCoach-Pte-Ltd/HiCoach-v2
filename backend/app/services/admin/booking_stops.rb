module Admin
  # Staff stop a student's login from booking, and lift it (spec, "Admin panel sign-in", students
  # piece, decided by Joshua on 9 Dec 2026). A stop needs a typed reason; lifting doesn't. Nobody is
  # sent a notification: staff explain in WhatsApp.
  module BookingStops
    def self.stop(user, reason:, by:, now:)
      reason = reason.to_s.strip
      raise Refused.new("Write why #{user.name} can't book.", field: :reason) if reason.empty?
      raise Refused.new("Keep the reason under #{BookingStop::REASON_MAX} characters.", field: :reason) if reason.length > BookingStop::REASON_MAX

      user.with_lock do
        raise Refused, "#{user.name} is already stopped from booking." if BookingStop.stopped?(user)

        BookingStop.create!(user: user, stopped_by: by, reason: reason, stopped_at: now)
      end
    end

    def self.lift(user, by:, now:)
      user.with_lock do
        stop = BookingStop.standing.find_by(user: user)
        raise Refused, "#{user.name} isn't stopped from booking." unless stop

        stop.update!(lifted_by: by, lifted_at: now)
        stop
      end
    end
  end
end
