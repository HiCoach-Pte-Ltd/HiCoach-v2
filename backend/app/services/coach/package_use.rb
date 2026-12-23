module Coach
  # How far a package's credit has been used, for the top students and Stats.
  module PackageUse
    # The credit of every paid package bought from the coach.
    def self.batches(coach_profile)
      CreditBatch.where(coach_profile: coach_profile).where.not(package_purchase_id: nil)
                 .includes(credit_uses: :lesson, package_purchase: :package_link).select { _1.from_package? && _1.package_purchase.paid? }
    end

    def self.finished?(batch) = used_minutes(batch) >= batch.minutes
    def self.used_minutes(batch) = uses(batch).sum(&:minutes)
    def self.last_used_at(batch) = uses(batch).map { _1.lesson.ends_at.in_time_zone }.max
    def self.bought_on(batch) = (batch.package_purchase.paid_at || batch.added_at).in_time_zone.to_date
    def self.uses(batch) = batch.credit_uses.select { _1.status == "used" }
    private_class_method :uses
  end
end
