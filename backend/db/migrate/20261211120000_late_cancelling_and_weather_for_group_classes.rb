# Cancelling a place in a group class late, and weather stopping a class partway (spec, "Paying for a
# class", Joshua, 11 Dec 2026).
class LateCancellingAndWeatherForGroupClasses < ActiveRecord::Migration[8.1]
  def up
    add_column :group_class_places, :late_charge_cents, :integer
    add_column :group_class_places, :still_counts, :boolean
    add_column :group_classes, :weather_step_minutes, :integer, null: false, default: 15
    add_column :group_classes, :weather_stopped_at, :datetime
    add_column :group_classes, :weather_played_minutes, :integer
    add_column :group_class_series, :weather_step_minutes, :integer, null: false, default: 15

    # Classes made before this keep the step their coach has now.
    %w[group_classes group_class_series].each do |table|
      execute <<~SQL.squish
        UPDATE #{table} SET weather_step_minutes = coach_profiles.weather_step_minutes
        FROM coach_profiles WHERE coach_profiles.id = #{table}.coach_profile_id
      SQL
    end
  end

  def down
    remove_column :group_class_places, :late_charge_cents
    remove_column :group_class_places, :still_counts
    remove_column :group_classes, :weather_step_minutes
    remove_column :group_classes, :weather_stopped_at
    remove_column :group_classes, :weather_played_minutes
    remove_column :group_class_series, :weather_step_minutes
  end
end
