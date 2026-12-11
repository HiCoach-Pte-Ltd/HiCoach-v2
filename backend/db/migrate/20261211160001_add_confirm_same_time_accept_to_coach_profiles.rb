# Whether accepting one of several requests for the same time asks the coach first, since it declines
# the others (spec, "Booking a lesson", Joshua, 11 Dec 2026). The coach turns it off with "Don't ask me
# again" on that question, and back on in Settings.
class AddConfirmSameTimeAcceptToCoachProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :coach_profiles, :confirm_same_time_accept, :boolean, null: false, default: true
  end
end
