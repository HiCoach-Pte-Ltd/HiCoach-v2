# Whether packages renew by themselves (spec, "Automatic renewal on and off", M263): only while a row stands. Airwallex's written
# agreement is needed first, so it starts off, and staff who approve payouts turn it on (Admin::RenewalSwitches). Each
# row is one time it was on, kept as the record.
#
# While it is off:
# - Nothing renews and nothing says that it will (Packages::Renew, which every other place asks; PackageLinks::Page).
# - A package bought then never renews, also once it is on: its buyer didn't see the box (Packages::Buy).
# - One bought with the box ticked keeps that until its last hour. If it gets there first, it stops for good and its buyer is
#   told what is left (Packages::Renew#stays_off), so turning this on never charges for a package used up meanwhile.
class RenewalSwitch < ApplicationRecord
  REASON_MAX = 500

  belongs_to :started_by, class_name: "User", optional: true
  belongs_to :ended_by, class_name: "User", optional: true

  scope :standing, -> { where(ended_at: nil) }

  def self.on? = standing.exists?
end
