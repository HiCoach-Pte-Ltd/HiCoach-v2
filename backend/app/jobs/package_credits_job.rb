# Every hour (spec, "Package money"):
#
# - Package credit that expired unused pays the coach the money still held for it ("Expired credits
#   on a 'Paid per lesson' package", 7 Dec 2026), from the day after its last day. Packages::Earn.
# - A package payment left unfinished (the student closed the page, and Airwallex's message about
#   it never arrived) is asked about again: one the bank approved gives its credit, and one nobody
#   finished is given up after 2 days. Packages::Buy.sweep.
# - A package nearly used up is told about, or renewed, if that was missed when its credit was
#   reserved (Packages::Renew).
# - Money that has reached the wallet of a coach who closed their account is asked to be paid on the
#   next Sunday, as the coach can no longer ask, and a photo, video or calendar connection that
#   closing couldn't delete is tried again (Coach::CloseAccount.sweep). After the expired credit
#   above, which can be such money.
class PackageCreditsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    Packages::Earn.expired(now: now)
    Packages::Buy.sweep(now: now) if Payments.on?
    Packages::Renew.sweep(now: now)
    Coach::CloseAccount.sweep(now: now)
  end
end
