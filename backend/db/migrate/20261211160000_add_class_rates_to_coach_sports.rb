# The coach's usual group class rates for a sport, by class size (spec, "Group classes", "Where they
# are set", Joshua, 8 Dec 2026): {"2" => 6000, "3" => 5000}, from 2 students up with no size missed.
# One student pays the sport's hourly rate, so it isn't kept twice. Empty until the coach sets them.
class AddClassRatesToCoachSports < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_sports, :class_rates, :jsonb, null: false, default: {}
  end
end
