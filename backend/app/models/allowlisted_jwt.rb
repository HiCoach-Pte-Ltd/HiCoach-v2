class AllowlistedJwt < ApplicationRecord
  belongs_to :user

  # Someone signing in again after their 30 days doesn't wait for the night: until then their own iPhone would read
  # as another one with Apple Calendar on.
  after_create do
    ended = user.allowlisted_jwts.where.not(id: id).where(exp: ..Time.current)
    ended.sweep if ended.exists?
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
