# The most one of HiCoach's promo codes takes off a lesson (Joshua, 23 Dec 2026), as it was when the lesson or weekly
# lesson was asked for. Left empty on what is booked already: a code used before keeps what was agreed, with no limit.
class AddPromoMostCents < ActiveRecord::Migration[8.1]
  def change
    add_column :lessons, :promo_most_cents, :integer
    add_column :recurring_series, :promo_most_cents, :integer
  end
end
