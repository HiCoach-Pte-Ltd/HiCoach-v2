# Every hour (spec, "Package money"):
#
# - Package credit that expired unused pays the coach the money still held for it ("Expired credits
#   on a 'Paid per lesson' package", 7 Dec 2026), from the day after its last day. Packages::Earn.
# - A package payment left unfinished (the student closed the page, and Airwallex's message about
#   it never arrived) is asked about again: one the bank approved gives its credit, and one nobody
#   finished is given up after 2 days. Packages::Buy.sweep.
# - A package nearly used up is told about, or renewed, if that was missed when its credit was
#   reserved (Packages::Renew).
class PackageCreditsJob < ApplicationJob
  queue_as :default

  def perform
    now = Time.current
    Packages::Earn.expired(now: now)
    Packages::Buy.sweep(now: now) if Payments.on?
    Packages::Renew.sweep(now: now)
  end
end
