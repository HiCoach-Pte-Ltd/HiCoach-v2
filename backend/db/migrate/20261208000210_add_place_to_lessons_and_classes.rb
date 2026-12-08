# A lesson, a weekly lesson, a group class and a weekly class each point at the place that was
# picked for them (spec, "Lesson places from Google Maps, 8 Dec 2026"), and carry the optional
# "Court or meeting point" line. location_name stays: it is the words shown for the place, and all
# there is for a place typed before places were picked.
class AddPlaceToLessonsAndClasses < ActiveRecord::Migration[8.1]
  TABLES = %i[lessons recurring_series group_classes group_class_series].freeze

  def change
    TABLES.each do |table|
      add_reference table, :place, type: :uuid, foreign_key: true
      add_column table, :location_detail, :string
    end
  end
end
