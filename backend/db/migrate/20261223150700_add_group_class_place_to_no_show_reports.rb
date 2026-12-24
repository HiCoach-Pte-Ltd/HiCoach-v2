# A report that the coach didn't show up can be about a student's place in a group class (NoShowReport).
class AddGroupClassPlaceToNoShowReports < ActiveRecord::Migration[8.1]
  def change
    change_column_null :no_show_reports, :lesson_id, true
    add_reference :no_show_reports, :group_class_place, type: :uuid, foreign_key: true, index: { unique: true }
    add_check_constraint :no_show_reports, "num_nonnulls(lesson_id, group_class_place_id) = 1", name: "no_show_reports_one_subject"
  end
end
