# The distance charge on a lesson (spec, "Distance surcharges"). Each lesson, and each weekly lesson
# (a series, which its weeks copy), keeps:
# - surcharge_tiers and surcharge_when_no_trip: the coach's distance charges and their choice for a
#   lesson with no trip, as they were at booking. A later change in Settings leaves them alone.
# - surcharge_cents: the charge for the trip to the lesson's place (0 for none).
# - surcharge_km: the distance that charge starts at, "5 km or more"; nil when there is no charge.
#   Google's own distance isn't kept: its terms don't allow storing it.
class AddDistanceChargesToLessons < ActiveRecord::Migration[8.1]
  def change
    %i[lessons recurring_series].each do |table|
      add_column table, :surcharge_cents, :integer, null: false, default: 0
      add_column table, :surcharge_km, :integer
      add_column table, :surcharge_tiers, :jsonb, null: false, default: []
      add_column table, :surcharge_when_no_trip, :boolean, null: false, default: false
    end
  end
end
