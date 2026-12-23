module Coach
  # How far a coach's packages have been used, for the top students and Stats.
  class PackageUse
    # The minutes lessons have used, and when the last of those lessons ended.
    Used = Data.define(:minutes, :last_at)
    NONE = Used.new(minutes: 0, last_at: nil)

    def self.bought_on(batch) = (batch.package_purchase.paid_at || batch.added_at).in_time_zone.to_date

    def initialize(coach_profile)
      @coach = coach_profile
    end

    # The credit of every paid package bought from the coach.
    def batches
      @batches ||= CreditBatch.where(coach_profile: @coach).where.not(package_purchase_id: nil)
                              .includes(package_purchase: :package_link).select { _1.from_package? && _1.package_purchase.paid? }
    end

    def finished?(batch) = used_minutes(batch) >= batch.minutes
    def used_minutes(batch) = used(batch).minutes
    def last_used_at(batch) = used(batch).last_at&.in_time_zone

    private

    # Added up in the database: a year of packages is over a thousand lessons.
    def used(batch)
      @used ||= CreditUse.where(credit_batch_id: batches.map(&:id), status: "used").joins(:lesson).group(:credit_batch_id)
                         .pluck(:credit_batch_id, Arel.sql("SUM(credit_uses.minutes)"), Arel.sql("MAX(lessons.ends_at)"))
                         .to_h { |id, minutes, last_at| [ id, Used.new(minutes: minutes, last_at: last_at) ] }
      @used.fetch(batch.id, NONE)
    end
  end
end
