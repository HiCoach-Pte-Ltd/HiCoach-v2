class AllowlistedJwt < ApplicationRecord
  belongs_to :user

  # Every day (config/recurring.yml): sign-ins whose 30 days have run out are deleted. Their token is
  # refused already; deleting the row also removes the phone it had (push_devices, by the cascade),
  # so no push goes to a phone whose sign-in has ended.
  def self.sweep(now: Time.current)
    Disposal.record!({ ended_sign_ins: where(exp: ..now).delete_all }, at: now)
  end
end
