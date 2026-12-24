class AllowlistedJwt < ApplicationRecord
  belongs_to :user

  # A sign-in stands until 30 days after it was last used (exp), and never past the token's own end, a year after
  # signing in (config/initializers/devise.rb): whoever got hold of a token can't keep it going for ever.
  KEPT_FOR = 30.days
  # The date is moved at most once a day, not at every request.
  MOVED_EVERY = 1.day

  # Someone signing in again after their 30 days doesn't wait for the night: until then their own iPhone would read
  # as another one with Apple Calendar on.
  after_create do
    ended = user.allowlisted_jwts.where.not(id: id).where(exp: ..Time.current)
    ended.sweep if ended.exists?
  end

  # The app sent this sign-in's token, whose own end is `token_ends`: false when it has run out, else its 30 days
  # start again. Written by id, so a sign-in deleted meanwhile (signed out, a new password, switched off) stays gone.
  def used!(token_ends, now: Time.current)
    return false if exp <= now

    ends = [ now + KEPT_FOR, token_ends ].min
    self.class.where(id: id).update_all(exp: ends) if ends >= exp + MOVED_EVERY
    true
  end

  # Every day (config/recurring.yml): sign-ins whose 30 days have run out are deleted. Their token is
  # refused already; deleting the row also removes the phone it had (push_devices, by the cascade),
  # so no push goes to a phone whose sign-in has ended.
  def self.sweep(now: Time.current)
    Disposal.record!({ ended_sign_ins: where(exp: ..now).end_all, ended_web_sign_ins: EndedWebSignIn.sweep }, at: now)
  end

  # Deletes sign-ins their person didn't sign out of themself, and tells whoever loses Apple Calendar with one. Returns how many.
  def self.end_all
    transaction do
      PhoneCalendars.tell_ended(all)
      delete_all
    end
  end
end
