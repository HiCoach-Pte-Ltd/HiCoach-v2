# HiCoach's fee on a package when the student's bank takes the whole payment: HiCoach doesn't keep it then. Below zero in the
# month the bank takes the money, and the same amount again when the dispute is won or dropped (Packages::Chargeback).
# Only the coach's yearly statement reads it (Coach::IncomeStatement): no money moves by it.
class PackageFeeChange < ApplicationRecord
  belongs_to :package_purchase

  validates :amount_cents, numericality: { only_integer: true, other_than: 0 }
  validates :changed_at, presence: true
end
