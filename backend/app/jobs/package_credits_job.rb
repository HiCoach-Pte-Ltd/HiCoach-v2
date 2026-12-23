# Every hour (spec, "Package money"):
#
# - Package credit that expired unused pays the coach the money still held for it ("Expired credits
#   on a 'Paid per lesson' package", 7 Dec 2026), from the day after its last day. Packages::Earn.
# - A package payment left unfinished (the student closed the page, and Airwallex's message about
#   it never arrived) is asked about again: one the bank approved gives its credit, and one nobody
#   finished is given up after 2 days (a renewal: within the hour, below). Packages::Buy.sweep.
# - A renewal that stopped in the middle is finished or given up, and the student told. Packages::Renew.cut_short.
# - A package nearly used up is told about, or renewed, if that was missed when its credit was
#   reserved (Packages::Renew).
# - For the accounts their own people closed (Identity::CloseAccount.sweep): a photo, video,
#   calendar connection or saved card that closing couldn't delete outside is tried again; money that
#   has reached a closed coach's wallet is asked to be paid on the next Sunday, as the coach can no
#   longer ask; and HiCoach is told of a closed student who holds unused credit. After the expired
#   credit above, which can be such money.
# - What is left in a removed coach's wallet is asked to be paid, 14 days after the removal
#   (Coach::RemovedPayout).
# - Credit that isn't booked and ends within 14 days: its payer is told once, in the daytime (Credits::EndsSoon).
class PackageCreditsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    Packages::Earn.expired(now: now)
    if Payments.on?
      Packages::Renew.cut_short(now: now)
      Packages::Buy.sweep(now: now)
    end
    Packages::Renew.sweep(now: now)
    Identity::CloseAccount.sweep(now: now)
    Coach::RemovedPayout.sweep(now: now)
    Credits::EndsSoon.sweep(now: now)
  end
end
