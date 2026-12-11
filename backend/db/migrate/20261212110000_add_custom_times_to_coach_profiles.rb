# A custom time on the booking page (spec, "A custom time, 11 Dec 2026"): a coach can turn them off
# in their settings. The switch starts on, for every coach already here too.
class AddCustomTimesToCoachProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :custom_times, :boolean, default: true, null: false
  end
end
