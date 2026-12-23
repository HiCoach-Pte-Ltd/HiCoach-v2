# A student's weather report can be about a group class, made for their place in it (StudentWeatherReport).
class AddGroupClassPlaceToStudentWeatherReports < ActiveRecord::Migration[8.1]
  def change
    change_column_null :student_weather_reports, :lesson_id, true
    add_reference :student_weather_reports, :group_class_place, type: :uuid, foreign_key: true, index: { unique: true }
    add_check_constraint :student_weather_reports, "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "student_weather_reports_one_subject"
  end
end
