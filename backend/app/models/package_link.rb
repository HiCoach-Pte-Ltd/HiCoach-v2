# A package the coach sends as a private link (spec, "Payment links"): hicoach.app/p/CODE, a random
# code and nothing personal (LinkCode). It shows the package as it is now, so a new price shows on
# links already sent. It closes when the coach pauses or deletes the package or cancels the link,
# and once it has been bought.
class PackageLink < ApplicationRecord
  include LinkCode

  belongs_to :coach_profile
  belongs_to :package
  belongs_to :payer, class_name: "User", optional: true
  belongs_to :learner, optional: true
  belongs_to :claimed_by, class_name: "User", optional: true
  has_many :package_purchases, dependent: :nullify

  def url = WebAddress.url("p/#{display_code}")

  def purchase = package_purchases.find { _1.status == "paid" }
  def bought? = !purchase.nil?
  def cancelled? = !cancelled_at.nil?
end
