# The phones push notices go to (slice 8; spec, Notifications, "Slice 8's choices": a phone belongs
# to one sign-in). The app sends its Firebase token after signing in and whenever the token or the
# phone's permissions change; each sign-in has one phone, so a new token replaces the sign-in's old
# one. A token another login holds moves to this sign-in: the phone is now signed in here.
#
# The row goes with its sign-in, by the database's cascade (allowlisted_jwts): signing out, switching
# the account off, a password change and the 30 days running out (AllowlistedJwt.sweep) remove it.
#
# A token is never put in a message or a log line: the logs filter the `token` parameter.
#
# Refused (Requests::Refused): invalid_device, for input the app should never send.
module PushDevices
  # Firebase's tokens are about 160 characters of letters, digits and `-_:`. Any visible ASCII is
  # taken, up to a length well past that.
  TOKEN = /\A[\x21-\x7E]{1,4096}\z/
  VERSION = /\A[\x20-\x7E]{1,40}\z/

  # Records or updates the phone of this sign-in (an AllowlistedJwt) and returns it.
  def self.record(sign_in, token:, platform:, allows_notifications:, allows_alarm:, app_version:, now: Time.current)
    refuse "Send the phone's push token." unless token.is_a?(String) && token.match?(TOKEN)
    refuse "platform is ios or android." unless PushDevice::PLATFORMS.include?(platform)
    refuse "allows_notifications is true or false." unless [ true, false ].include?(allows_notifications)
    refuse "allows_alarm is true or false." unless [ true, false ].include?(allows_alarm)
    refuse "app_version is up to 40 characters." unless app_version.is_a?(String) && app_version.match?(VERSION)

    attempts = 0
    begin
      PushDevice.transaction do
        PushDevice.where(token: token).where.not(allowlisted_jwt_id: sign_in.id).delete_all
        device = PushDevice.find_or_initialize_by(allowlisted_jwt_id: sign_in.id)
        device.update!(user_id: sign_in.user_id, token: token, platform: platform, allows_notifications: allows_notifications,
                       allows_alarm: allows_alarm, app_version: app_version, last_seen_at: now)
        device
      end
    rescue ActiveRecord::RecordNotUnique
      # The same phone sent twice at once, and the other request saved first: this one now updates its row.
      attempts += 1
      retry if attempts < 2
      raise
    end
  end

  # Removes the login's phone with this token. False when the login has no phone with it (someone
  # else's, unknown, or removed already).
  def self.remove(user, token)
    PushDevice.where(user_id: user.id, token: token).delete_all.positive?
  end

  def self.refuse(message) = raise(Requests::Refused.new("invalid_device", message))
  private_class_method :refuse
end
