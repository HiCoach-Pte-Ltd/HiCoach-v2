# After each test: no entry of any coach's wallet has a fee of HiCoach's below zero in the yearly statement. Only what was
# counted as paid and then nobody pays (Disagreements::GiveBack) may: its fee goes off again with it.
module NoFeeBelowZero
  extend ActiveSupport::Concern

  included { teardown { assert_no_fee_below_zero } }

  def assert_no_fee_below_zero
    CoachProfile.where(id: CoachEarning.select(:coach_profile_id)).find_each do |coach|
      Coach::IncomeStatement.new(coach).years.each do |year|
        statement = Coach::IncomeStatement.new(coach, year: year)
        statement.send(:by_month).values.flatten.each do |entry|
          next if entry.source == "refund" && entry.subject&.unpaid_charge&.paid_to == UnpaidCharge::NOBODY

          fee = statement.send(:paid_for, entry) - entry.amount_cents
          assert_operator fee, :>=, 0, "HiCoach's fee for a #{entry.source} of #{entry.amount_cents} cents to #{coach.slug}"
        end
      end
    end
  end
end
