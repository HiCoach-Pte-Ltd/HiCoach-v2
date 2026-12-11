# A lesson has just reserved credit from a package that has an hour or less left: the student is told
# it will renew, or it renews (Packages::Renew). When Airwallex can't be reached, the hourly
# PackageCreditsJob tries again.
class RenewPackageJob < ApplicationJob
  queue_as :default

  def perform(purchase_id)
    purchase = PackagePurchase.find_by(id: purchase_id)
    Packages::Renew.new(purchase, now: Time.current).call if purchase
  rescue Payments::Unavailable => e
    Rails.logger.warn("Package renewal #{purchase_id}: #{e.message}")
  end
end
