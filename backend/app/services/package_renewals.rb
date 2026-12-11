# Which packages auto-renew can be switched on or off for (Packages::Renew).
module PackageRenewals
  # Not renewed yet, still on offer, and its credit still bookable.
  def self.can_renew?(purchase, now:)
    batch = purchase.credit_batch
    purchase.paid? && purchase.renewed_at.nil? && purchase.package.active? && batch.present? &&
      batch.expires_on >= Credits.today(now)
  end
end
