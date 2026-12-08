# Leaving and cancelling a group class (spec, "Leaving and cancelling a class", 8 Dec 2026). A class
# is cancelled by the coach (for the weather, or for another reason with a note), by the coach's
# holiday, or when too few students are in it (cancelled_reason). A student who gives up a place, or
# a weekly class as a whole, keeps the row with when they left.
#
# Classes follow the lesson rules (Decided, 8 Dec 2026): a class keeps the cancellation window the
# coach had when it was made, and is checked for too few students at 8 pm the night before and once
# more when that window closes (window_checked_at); and a class the coach cancels less than 24 hours
# before it gets a penalty point, so a point is for a lesson or for a class.
class AddCancellingToGroupClasses < ActiveRecord::Migration[8.1]
  def change
    add_column :group_classes, :cancelled_reason, :string
    add_column :group_classes, :cancelled_note, :string
    add_column :group_classes, :cancelled_at, :datetime
    add_column :group_class_places, :cancelled_at, :datetime
    add_column :group_class_members, :cancelled_at, :datetime

    %i[group_classes group_class_series].each do |table|
      add_column table, :cancellation_window_hours, :integer, null: false, default: 24
      add_column table, :cancellation_night_before_minute, :integer
    end
    add_column :group_classes, :window_checked_at, :datetime
    reversible do |direction|
      direction.up do
        %w[group_classes group_class_series].each do |table|
          execute <<~SQL.squish
            UPDATE #{table} SET cancellation_window_hours = coach_profiles.cancellation_window_hours,
                                cancellation_night_before_minute = coach_profiles.cancellation_night_before_minute
            FROM coach_profiles WHERE coach_profiles.id = #{table}.coach_profile_id
          SQL
        end
      end
    end

    change_column_null :penalty_points, :lesson_id, true
    add_reference :penalty_points, :group_class, type: :uuid, foreign_key: true, index: { unique: true }
  end
end
